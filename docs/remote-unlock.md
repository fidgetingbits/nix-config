# Unlocking a host remotely with the YubiKey

Hosts with `services.remoteLuksUnlock` wait for the LUKS passphrase over SSH in
the initrd. `just unlock <host>` decrypts that passphrase with a plugged-in
YubiKey and types it in.

The passphrases live in nix-secrets `sops/luks.yaml`, one entry per host. The
file is encrypted to the `yk_*` keys in `.sops.yaml` and to no host.

## Setting up a host

1. `just luks-passphrase <host>` asks for the passphrase and stores it. The
   first run also adds the creation rule for `sops/luks.yaml`. It doesn't check
   the passphrase against the disk.
2. Commit nix-secrets.
3. The host's initrd public key has to be in nix-secrets as
   `keys/<host>/initrd.pub`, and this machine rebuilt with it. Without a pinned
   key, `just unlock` refuses to send the passphrase.

Run step 1 again after changing a LUKS passphrase.

## Unlocking

`just unlock <host>` can be started right after a reboot. It waits for the
unlock prompt, asks for the YubiKey PIN and touches, sends the passphrase, and
waits until the booted system answers. Each wait lasts 3 minutes; set
`UNLOCK_WAIT` (seconds) for hosts that take longer.

On hosts with a YubiKey enrolled in LUKS, `luksAbsentKey` makes the SSH prompt
ask for the passphrase instead of the PIN.
