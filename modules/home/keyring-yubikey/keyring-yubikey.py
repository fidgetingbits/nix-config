"""Open the GNOME login keyring with a YubiKey touch. See default.nix."""

import argparse
import getpass
import json
import os
import re
import secrets
import subprocess
import sys
import tempfile
import termios
import time
from contextlib import contextmanager
from pathlib import Path

from jeepney import DBusAddress, MessageType, message_bus, new_method_call
from jeepney.io.blocking import open_dbus_connection

# Set by the wrapper, like KEYRING_YUBIKEY_SERIALS
DATA_DIR = Path(os.environ["KEYRING_YUBIKEY_DIR"])
IDENTITIES = DATA_DIR / "identities.txt"
PASSWORD = DATA_DIR / "password.age"

SECRETS = "org.freedesktop.secrets"
SERVICE = "org.freedesktop.Secret.Service"
COLLECTION = "org.freedesktop.Secret.Collection"
# What Seahorse and the PAM module's daemon use too, but without API guarantees
INTERNAL = "org.gnome.keyring.InternalUnsupportedGuiltRiddenInterface"
LOGIN = "/org/freedesktop/secrets/collection/login"

HEADER = "# yubikey: "
TOUCH_SECS = 60
KEY_WAIT_SECS = 10
NOTIFIER_WAIT_SECS = 10


class Failure(Exception):
    pass


class Keyring:
    def __init__(self):
        self.bus = open_dbus_connection("SESSION")
        _, self.session = self.call(
            "/org/freedesktop/secrets",
            SERVICE,
            "OpenSession",
            "sv",
            ("plain", ("s", "")),
        )

    def call(self, path, interface, method, signature=None, body=()):
        address = DBusAddress(path, SECRETS, interface)
        reply = self.bus.send_and_get_reply(
            new_method_call(address, method, signature, body)
        )
        if reply.header.message_type == MessageType.error:
            raise Failure(f"{method}: {reply.body[0] if reply.body else 'failed'}")
        return reply.body

    def internal(self, method, signature, *body):
        return self.call("/org/freedesktop/secrets", INTERNAL, method, signature, body)

    def secret(self, password):
        # Tied to this connection's session
        return (self.session, b"", password.encode(), "text/plain")

    def get(self, path, interface, prop):
        ((_, value),) = self.call(
            path, "org.freedesktop.DBus.Properties", "Get", "ss", (interface, prop)
        )
        return value

    def collections(self):
        return self.get("/org/freedesktop/secrets", SERVICE, "Collections")

    def exists(self):
        return LOGIN in self.collections()

    def locked(self, path=LOGIN):
        return self.get(path, COLLECTION, "Locked")

    def unlock(self, password):
        self.internal(
            "UnlockWithMasterPassword", "o(oayays)", LOGIN, self.secret(password)
        )

    def change(self, old, new):
        self.internal(
            "ChangeWithMasterPassword",
            "o(oayays)(oayays)",
            LOGIN,
            self.secret(old),
            self.secret(new),
        )

    def create(self, password):
        # The label also picks the file and object names, so keep it lowercase
        self.internal(
            "CreateWithMasterPassword",
            "a{sv}(oayays)",
            {f"{COLLECTION}.Label": ("s", "login")},
            self.secret(password),
        )
        if not self.exists():
            raise Failure("the new keyring isn't the login keyring")
        self.call(
            "/org/freedesktop/secrets", SERVICE, "SetAlias", "so", ("default", LOGIN)
        )

    def wait_for_notifier(self):
        """The touch popup is lost if nothing shows notifications yet."""
        ask = message_bus.NameHasOwner("org.freedesktop.Notifications")
        deadline = time.monotonic() + NOTIFIER_WAIT_SECS
        while time.monotonic() < deadline:
            if self.bus.send_and_get_reply(ask).body[0]:
                return
            time.sleep(0.2)

    @contextmanager
    def popup(self, message):
        """Show a message until the block ends. Only for the service, since a
        terminal shows the printed one."""
        print(message)
        if sys.stdout.isatty():
            yield
            return
        self.wait_for_notifier()
        notifier = DBusAddress(
            "/org/freedesktop/Notifications",
            "org.freedesktop.Notifications",
            "org.freedesktop.Notifications",
        )
        reply = self.bus.send_and_get_reply(
            new_method_call(
                notifier,
                "Notify",
                "susssasa{sv}i",
                ("Keyring", 0, "dialog-password", "Open the keyring", message)
                + ([], {}, TOUCH_SECS * 1000),
            )
        )
        shown = reply.header.message_type != MessageType.error
        try:
            yield
        finally:
            if shown:
                self.bus.send_and_get_reply(
                    new_method_call(
                        notifier, "CloseNotification", "u", (reply.body[0],)
                    )
                )


def notify(message):
    print(message, file=sys.stderr)
    if not sys.stderr.isatty():
        subprocess.run(
            ["notify-send", "--app-name=Keyring", "Keyring still locked", message],
            check=False,
        )


def plugged_in(serials):
    """Names of the plugged-in YubiKeys, out of the configured ones."""
    listed = subprocess.run(
        ["ykman", "list", "--serials"], capture_output=True, text=True, check=False
    ).stdout.split()
    return [name for name, serial in serials.items() if str(serial) in listed]


def enrolled():
    """Enrolled YubiKey name -> (identity, recipient)."""
    keys = {}
    if IDENTITIES.exists():
        for block in IDENTITIES.read_text().split(HEADER)[1:]:
            keys[block.split("\n", 1)[0].strip()] = parse_identity(block)
    return keys


def parse_identity(text):
    identity = re.search(r"^AGE-PLUGIN-FIDO2-HMAC-1\S+$", text, re.MULTILINE)
    # The plugin can print a classic recipient too, which age warns about
    recipient = re.search(r"\bage1pq1[a-z0-9]+", text) or re.search(
        r"\bage1[a-z0-9]+", text
    )
    if not identity or not recipient:
        raise Failure("no separate identity, press 1 (yes) for that question")
    return identity[0], recipient[0]


def needs_pin(identity):
    # The data starts with two version bytes and a PIN flag byte, so the flag's
    # bit is in the fifth 5-bit character. Q and P are the ones without it
    return identity.removeprefix("AGE-PLUGIN-FIDO2-HMAC-1")[4] not in "QP"


def write_private(path, data):
    """Replace a file in one step, so a failure leaves the old one."""
    DATA_DIR.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=DATA_DIR)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
        os.replace(tmp, path)
    except BaseException:
        os.unlink(tmp)
        raise


def decrypt(data, names, keys):
    """Decrypt with the first of the named YubiKeys, which takes a touch."""
    with tempfile.NamedTemporaryFile("w", suffix=".txt") as identity:
        identity.write("".join(f"{keys[name][0]}\n" for name in names))
        identity.flush()
        try:
            result = subprocess.run(
                ["age", "--decrypt", "--identity", identity.name],
                input=data,
                stdout=subprocess.PIPE,
                timeout=TOUCH_SECS,
                check=False,
            )
        except subprocess.TimeoutExpired as e:
            raise Failure("The YubiKey wasn't touched in time") from e
    if result.returncode != 0:
        raise Failure("The YubiKey couldn't decrypt the keyring password")
    return result.stdout.decode()


def decrypt_patiently(data, names, keys):
    """The key gives up on a touch before we do, so ask again until then."""
    deadline = time.monotonic() + TOUCH_SECS
    while True:
        started = time.monotonic()
        try:
            return decrypt(data, names, keys)
        except Failure:
            now = time.monotonic()
            # Failing right away means that something else is wrong
            if now > deadline or now - started < 5:
                raise


def encrypt(password, recipients):
    args = [arg for r in recipients for arg in ("--recipient", r)]
    result = subprocess.run(
        ["age", "--encrypt", *args],
        input=password.encode(),
        stdout=subprocess.PIPE,
        check=False,
    )
    if result.returncode != 0:
        raise Failure("couldn't encrypt the keyring password")
    return result.stdout


def unlock(serials):
    if not PASSWORD.exists():
        raise Failure("Set it up first with: keyring-yubikey setup")
    keyring = Keyring()
    if not keyring.exists():
        raise Failure("There is no login keyring, make one with: keyring-yubikey setup")
    if not keyring.locked():
        print("The keyring is already open")
        return

    keys = enrolled()
    deadline = time.monotonic() + KEY_WAIT_SECS
    while not (names := [n for n in plugged_in(serials) if n in keys]):
        if time.monotonic() > deadline:
            raise Failure(f"{' or '.join(keys)} isn't plugged in")
        time.sleep(0.5)

    with keyring.popup(f"Touch {' or '.join(names)} to open the keyring"):
        password = decrypt_patiently(PASSWORD.read_bytes(), names, keys)
    # Someone may have typed the password in the meantime
    if keyring.locked():
        keyring.unlock(password)
    print("The keyring is open")


def ask(question):
    # The age plugin reads a single key, so an Enter after it would answer this
    if sys.stdin.isatty():
        termios.tcflush(sys.stdin, termios.TCIFLUSH)
    return input(f"{question} [y/N] ").strip().lower() == "y"


def enroll(name, serials):
    if plugged_in(serials) != [name]:
        raise Failure(f"plug in {name}, and no other YubiKey")
    print("Press 2 (no) for requiring a PIN, then 1 (yes) for a separate identity")
    result = subprocess.run(
        ["age-plugin-fido2-hmac", "--generate"],
        stdout=subprocess.PIPE,
        text=True,
        check=False,
    )
    if result.returncode != 0:
        raise Failure("no identity was made")
    if needs_pin(parse_identity(result.stdout)[0]):
        raise Failure(
            "it would ask for the PIN every time, press 2 (no) for that question"
        )
    old = IDENTITIES.read_text() if IDENTITIES.exists() else ""
    write_private(IDENTITIES, f"{old}{HEADER}{name}\n{result.stdout}".encode())


def setup(serials):
    """Every step can be skipped or repeated, so run this again after a failure."""
    keyring = Keyring()

    added = False
    for name in serials:
        while name not in enrolled():
            if not ask(f"Enroll {name}? Plug in only that YubiKey first"):
                break
            try:
                enroll(name, serials)
                added = True
            except Failure as e:
                print(f"{name} wasn't enrolled: {e}")
    keys = enrolled()
    if not keys:
        raise Failure("No YubiKey is enrolled")
    print(f"Enrolled: {', '.join(keys)}")

    def read_password(data):
        while True:
            names = [n for n in plugged_in(serials) if n in keys]
            if names:
                try:
                    print(f"Touch {' or '.join(names)}")
                    return decrypt(data, names, keys)
                except Failure as e:
                    print(e)
            if not ask(f"Try again? {' or '.join(keys)} has to be plugged in"):
                raise Failure("Stopped, nothing else was changed")

    recipients = [recipient for _, recipient in keys.values()]
    if not PASSWORD.exists():
        password = secrets.token_urlsafe(24)
        data = encrypt(password, recipients)
        # The keyring gets this password next, so be sure it can be read back
        if read_password(data) != password:
            raise Failure("The encrypted password doesn't match, nothing was changed")
        write_private(PASSWORD, data)
    else:
        password = read_password(PASSWORD.read_bytes())
        if added or ask("Encrypt the password to every enrolled YubiKey again?"):
            write_private(PASSWORD, encrypt(password, recipients))

    set_keyring_password(keyring, password)

    for path in keyring.collections():
        if path != LOGIN and keyring.locked(path):
            label = keyring.get(path, COLLECTION, "Label")
            print(
                f'NOTE: The keyring "{label}" has its own password. Tick "unlock '
                'automatically" the next time an app asks for it.'
            )
    if ask("Show the password, to keep a copy in Proton Pass?"):
        print(password)
    print("Done. The next login asks for a touch.")


def set_keyring_password(keyring, password):
    if not keyring.exists():
        keyring.create(password)
        print("Made a new login keyring")
        return
    try:
        # Only works if it's the password already
        keyring.change(password, password)
        print("The login keyring already uses this password")
        return
    except Failure:
        pass
    while True:
        old = getpass.getpass("Current password of the login keyring: ")
        try:
            keyring.change(old, password)
            print("Changed the password of the login keyring, its secrets are kept")
            return
        except Failure as e:
            print(e)
        if not ask("Try another password?"):
            raise Failure("The login keyring still has its old password")


def main():
    parser = argparse.ArgumentParser(
        prog="keyring-yubikey",
        description="Open the GNOME login keyring with a YubiKey touch",
    )
    parser.add_argument("command", choices=["unlock", "setup"])
    command = parser.parse_args().command
    # YubiKey name -> serial number, set by the wrapper
    serials = json.loads(os.environ["KEYRING_YUBIKEY_SERIALS"])
    try:
        if command == "setup":
            setup(serials)
        else:
            unlock(serials)
    except Failure as e:
        if command == "unlock":
            notify(f"{e}. To try again, run: keyring-yubikey unlock")
        else:
            print(e, file=sys.stderr)
        sys.exit(1)
    except (KeyboardInterrupt, EOFError):
        sys.exit("\nStopped. Run it again to continue.")


if __name__ == "__main__":
    main()
