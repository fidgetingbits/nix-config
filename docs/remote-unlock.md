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

## Sealing the initrd host key with the TPM

On a host with Secure Boot, `services.remoteLuksUnlock.sealWithTpm = true`
keeps the initrd host key and the notification mail settings off the ESP in
plain text. The running system seals them with the TPM and PCR 7 into
`/boot/loader/credentials/`, and the initrd decrypts them before sshd starts
(`modules/hosts/initrd-tpm-credentials.nix`).

1. Enable it and rebuild. `initrd-tpm-seal` runs during the switch;
   `ls /boot/loader/credentials` shows `initrd-ssh-host-key.cred` (and
   `initrd-msmtprc.cred`).
2. Reboot and check that `just unlock <host>` still works.
3. Initrds of older generations on the ESP still hold the plain key until
   lanzaboote removes those generations, so switch to a new key as below.

After enrolling Secure Boot keys or applying a dbx update, the next boot can't
open the credentials, so that boot needs the passphrase at the keyboard. The
running system then seals them again. Plan those updates for when someone can
reach the machine.

### A new, post-quantum host key

The same steps work with a new key. Make it with OpenSSH 10.6 or newer:

```sh
ssh-keygen -t mldsa44-ed25519 -N "" -C "" -f initrd_key
```

Put the private key in the host's sops file under `keys/ssh/initrd` and the
public key in nix-secrets as `keys/<host>/initrd-mldsa.pub`, next to the old
`initrd.pub`. Every `keys/<host>/initrd*.pub` is pinned, so this machine trusts
both while the host changes over; rebuild this machine before rebooting the
host. Remove the old `initrd.pub` once the host has booted with the new key.
