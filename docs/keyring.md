# Opening the GNOME keyring at login

Hosts log in automatically, so nobody types a password that could open the login
keyring. There are two ways around that:

| Disk unlocked with | Keyring opened by | Module |
| --- | --- | --- |
| the LUKS passphrase | the same passphrase, so it has to be the keyring's password | `luks-keyring-unlock` (on by default) |
| a YubiKey | a touch right after login | `keyring-yubikey` (home-manager) |

## With a YubiKey

`keyring-yubikey` gives the keyring a random password. It's encrypted to
touch-only identities of the YubiKeys in `keyring-yubikey.keys`, any of which can
open it. The files are in `~/.local/share/keyring-yubikey`.

Run this once per host, in the desktop session, after rebuilding:

```bash
keyring-yubikey setup
```

It enrolls the YubiKeys one at a time (PIN, then two touches each) and changes
the password of the login keyring, so have the current one ready. Saved secrets
are kept. It ends by offering to show the new password, for a copy in the
password manager.

Run it again to add a YubiKey or to continue after a failure. Finished steps
aren't repeated.

At login, a notification asks for the touch, next to the usual one from the touch
detector. If no YubiKey is found at first, it waits up to a minute for one. After
that, or after a missed touch:

```bash
keyring-yubikey unlock
```

Apps that ask for the keyring before the touch wait for it, and no password popup
opens. If the touch doesn't come, their request is cancelled, and the popup is
back for the next one.

Other keyrings than the login one have their own passwords. They open with the
same touch once "Automatically unlock this keyring whenever I'm logged in" was
ticked in their popup.

Each time the touch opens the keyring, a copy of it from just before is kept in
`~/.local/share/keyring-yubikey/login.keyring`. If the keyring stops accepting its
password, put that copy back and reboot. Secrets saved since that login are lost:

```bash
mv ~/.local/share/keyrings/login.keyring ~/login.keyring.broken
cp ~/.local/share/keyring-yubikey/login.keyring ~/.local/share/keyrings/
```

Without a copy or a backup that opens, its secrets are lost. Move
`~/.local/share/keyrings` away, reboot, and run the setup to make a new one.
