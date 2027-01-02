"""Open the GNOME login keyring with a YubiKey touch. See default.nix."""

import argparse
import base64
import getpass
import json
import os
import re
import secrets
import subprocess
import sys
import tempfile
import termios
import threading
import time
from contextlib import contextmanager, suppress
from pathlib import Path

from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from cryptography.hazmat.primitives.kdf.hkdf import HKDF
from cryptography.hazmat.primitives.padding import PKCS7
from jeepney import (
    DBusAddress,
    HeaderFields,
    MessageType,
    message_bus,
    new_error,
    new_method_call,
    new_method_return,
)
from jeepney.io.blocking import open_dbus_connection

# Set by the wrapper, like KEYRING_YUBIKEY_SERIALS
DATA_DIR = Path(os.environ["KEYRING_YUBIKEY_DIR"])
IDENTITIES = DATA_DIR / "identities.txt"
PASSWORD = DATA_DIR / "password.age"
KEYRING_FILE = DATA_DIR.parent / "keyrings/login.keyring"
# The keyring as it was the last time that the password opened it
KEYRING_COPY = DATA_DIR / "login.keyring"

SECRETS = "org.freedesktop.secrets"
SERVICE = "org.freedesktop.Secret.Service"
COLLECTION = "org.freedesktop.Secret.Collection"
# What Seahorse and the PAM module's daemon use too, but without API guarantees
INTERNAL = "org.gnome.keyring.InternalUnsupportedGuiltRiddenInterface"
LOGIN = "/org/freedesktop/secrets/collection/login"

HEADER = "# yubikey: "
TOUCH_SECS = 60
KEY_WAIT_SECS = 60
KEY_READ_SECS = 8
UNREADABLE_SECS = 5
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

    def stored_passwords(self):
        """Passwords of other keyrings, which GNOME keeps in the login keyring for
        "automatically unlock"."""
        passwords = []
        for item in self.get(LOGIN, COLLECTION, "Items"):
            interface = "org.freedesktop.Secret.Item"
            if "keyring" in self.get(item, interface, "Attributes"):
                ((_, _, value, _),) = self.call(
                    item, interface, "GetSecret", "o", (self.session,)
                )
                passwords.append(value.decode())
        return passwords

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


class Exchange:
    """How gcr passes a password over D-Bus ("sx-aes-1"): Diffie-Hellman with the
    1536-bit group of RFC 3526, then HKDF-SHA256 and AES-128-CBC."""

    PRIME = int(
        "FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74"
        "020BBEA63B139B22514A08798E3404DDEF9519B3CD3A431B302B0A6DF25F1437"
        "4FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7ED"
        "EE386BFB5A899FA5AE9F24117C4B1FE649286651ECE45B3DC2007CB8A163BF05"
        "98DA48361C55D39A69163FA8FD24CF5F83655D23DCA3AD961C62F356208552BB"
        "9ED529077096966D670C354E4ABC9804F1746C08CA237327FFFFFFFFFFFFFFFF",
        16,
    )
    SIZE = 192

    def __init__(self):
        self.private = secrets.randbelow(self.PRIME - 3) + 2
        self.peer = None

    def receive(self, message):
        public = re.search(r"^public=(\S+)$", message, re.MULTILINE)
        if public:
            self.peer = int.from_bytes(base64.b64decode(public[1]), "big")

    def send(self, secret=None):
        fields = {"public": pow(2, self.private, self.PRIME).to_bytes(self.SIZE, "big")}
        if secret is not None:
            shared = pow(self.peer, self.private, self.PRIME).to_bytes(self.SIZE, "big")
            key = HKDF(hashes.SHA256(), 16, salt=None, info=None).derive(shared)
            iv = secrets.token_bytes(16)
            padder = PKCS7(128).padder()
            cipher = Cipher(algorithms.AES(key), modes.CBC(iv)).encryptor()
            padded = padder.update(secret.encode()) + padder.finalize()
            fields |= {"secret": cipher.update(padded) + cipher.finalize(), "iv": iv}
        return "[sx-aes-1]\n" + "".join(
            f"{name}={base64.b64encode(value).decode()}\n"
            for name, value in fields.items()
        )


class Prompter(threading.Thread):
    """Stands in for the program that shows the keyring's password popups.

    Requests wait until finish(), and are then answered with the passwords it got.
    The apps behind them get their secrets as if someone had typed the password."""

    NAME = "org.gnome.keyring.SystemPrompter"
    CALLBACK = "org.gnome.keyring.internal.Prompter.Callback"

    def __init__(self):
        super().__init__(daemon=True)
        self.bus = open_dbus_connection("SESSION")
        self.prompts = {}  # (sender, path) -> Exchange, waiting, passwords tried
        self.passwords = None
        # Don't queue: a popup that's already open keeps the name
        reply = self.bus.send_and_get_reply(message_bus.RequestName(self.NAME, 4))
        self.active = reply.body[0] == 1
        if self.active:
            self.start()

    def finish(self, passwords):
        self.passwords = passwords
        if self.active:
            self.join(timeout=10)

    def run(self):
        idle = 0
        # Prompts may still be on their way when the keyring opens
        while idle < 10:
            try:
                message = self.bus.receive(timeout=0.1)
                if message.header.message_type == MessageType.method_call:
                    self.handle(message)
            except TimeoutError:
                pass
            if self.passwords is not None:
                for key, prompt in list(self.prompts.items()):
                    if prompt["waiting"]:
                        self.answer(key, prompt)
                idle = 0 if self.prompts else idle + 1

    def handle(self, message):
        fields = message.header.fields
        member = fields.get(HeaderFields.member)
        if member not in ("BeginPrompting", "PerformPrompt", "StopPrompting"):
            self.bus.send(
                new_error(message, "org.freedesktop.DBus.Error.UnknownMethod")
            )
            return
        self.bus.send(new_method_return(message))
        key = (fields[HeaderFields.sender], message.body[0])
        if member == "BeginPrompting":
            prompt = {"exchange": Exchange(), "waiting": False, "tried": 0}
            self.prompts[key] = prompt | {"properties": {}, "type": None}
            self.ready(key, "", self.prompts[key]["exchange"].send())
        elif member == "StopPrompting":
            self.prompts.pop(key, None)
            self.callback(key, "PromptDone")
        elif key in self.prompts:
            _, kind, properties, exchange = message.body
            prompt = self.prompts[key]
            prompt["type"] = kind
            prompt["properties"] |= {name: v for name, (_, v) in properties.items()}
            prompt["exchange"].receive(exchange)
            prompt["waiting"] = True

    def answer(self, key, prompt):
        prompt["waiting"] = False
        if (
            prompt["type"] == "password"
            and not prompt["properties"].get("password-new")
            and prompt["tried"] < len(self.passwords)
            and key[0] == self.keyring_daemon()
        ):
            # After a wrong password, the same prompt comes back
            password = self.passwords[prompt["tried"]]
            prompt["tried"] += 1
            self.ready(key, "yes", prompt["exchange"].send(password))
        else:
            self.ready(key, "no", prompt["exchange"].send())

    def keyring_daemon(self):
        # Not on self.bus, which would drop messages that arrive meanwhile
        with open_dbus_connection("SESSION") as bus:
            reply = bus.send_and_get_reply(message_bus.GetNameOwner(SECRETS))
            return reply.body[0]

    def ready(self, key, reply, exchange):
        self.callback(key, "PromptReady", "sa{sv}s", (reply, {}, exchange))

    def callback(self, key, method, signature=None, body=()):
        sender, path = key
        address = DBusAddress(path, sender, self.CALLBACK)
        self.bus.send(new_method_call(address, method, signature, body))


def notify(message):
    print(message, file=sys.stderr)
    if not sys.stderr.isatty():
        subprocess.run(
            ["notify-send", "--app-name=Keyring", "Keyring still locked", message],
            check=False,
        )


def read_serials():
    """Serial numbers of the plugged-in YubiKeys, and what ykman said."""
    try:
        result = subprocess.run(
            ["ykman", "list", "--serials"],
            capture_output=True,
            text=True,
            timeout=KEY_READ_SECS,
            check=False,
        )
    except subprocess.TimeoutExpired:
        return [], "no answer"
    return result.stdout.split(), result.stderr.strip()


def plugged_in(serials):
    """Names of the plugged-in YubiKeys, out of the configured ones."""
    listed, _ = read_serials()
    return [name for name, serial in serials.items() if str(serial) in listed]


def yubikey_devices():
    """Device files of the YubiKeys that the kernel sees -> whether we may use them."""
    devices = {}
    for info in Path("/sys/class/hidraw").glob("*/device/uevent"):
        with suppress(OSError):
            if ":00001050:" in info.read_text():
                device = f"/dev/{info.parts[-3]}"
                devices[device] = os.access(device, os.R_OK | os.W_OK)
    return devices


def wait_for_key(keyring, serials, keys):
    """Names of the YubiKeys to try, out of the enrolled ones.

    Right after boot, ykman can fail to read a key that works for everything else.
    If that lasts, try all enrolled keys, since age finds the right one itself."""
    wanted = " or ".join(keys)
    started = time.monotonic()
    logged = None

    def look():
        nonlocal logged
        listed, said = read_serials()
        names = [name for name in keys if str(serials.get(name)) in listed]
        if names:
            return names
        waited = time.monotonic() - started
        devices = yubikey_devices()
        state = (len(listed), devices, said)
        if state != logged:
            logged = state
            access = [
                f"{d} {'usable' if ok else 'no access'}" for d, ok in devices.items()
            ]
            print(
                f"{waited:.1f}s: no {wanted}. ykman listed {len(listed)} keys, "
                f"devices: {', '.join(access) or 'none'}. {said}",
                file=sys.stderr,
            )
        if not listed and any(devices.values()) and waited > UNREADABLE_SECS:
            print("Trying the YubiKey that ykman can't read", file=sys.stderr)
            return list(keys)
        return []

    if names := look():
        return names
    with keyring.popup(f"Waiting for {wanted}"):
        while time.monotonic() - started < KEY_WAIT_SECS:
            if names := look():
                return names
            time.sleep(0.5)
    raise Failure(f"{wanted} wasn't found")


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
    # First, so that no app gets to open a password popup
    prompter = Prompter()
    passwords = []
    try:
        passwords = unlock_with_touch(serials)
    finally:
        prompter.finish(passwords)


def unlock_with_touch(serials):
    """Open the keyring, and return the passwords that waiting apps may need."""
    if not PASSWORD.exists():
        raise Failure("Set it up first with: keyring-yubikey setup")
    keyring = Keyring()
    if not keyring.exists():
        raise Failure("There is no login keyring, make one with: keyring-yubikey setup")
    if not keyring.locked():
        print("The keyring is already open")
        return keyring.stored_passwords()

    keys = enrolled()
    names = wait_for_key(keyring, serials, keys)
    with keyring.popup(f"Touch {' or '.join(names)} to open the keyring"):
        password = decrypt_patiently(PASSWORD.read_bytes(), names, keys)
    # Someone may have typed the password in the meantime
    if keyring.locked():
        content = KEYRING_FILE.read_bytes() if KEYRING_FILE.exists() else None
        keyring.unlock(password)
        if content:
            try:
                write_private(KEYRING_COPY, content)
            except OSError as e:
                print(f"Couldn't copy the keyring: {e}", file=sys.stderr)
    print("The keyring is open")
    return [password, *keyring.stored_passwords()]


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
