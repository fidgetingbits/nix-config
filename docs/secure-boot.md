# Secure Boot

`fidgetingbits.secureBoot.enable` replaces systemd-boot with lanzaboote, which
signs the kernel and initrd with the host's own keys. The keys live in
`/var/lib/sbctl` (persisted on impermanent hosts) and are backed up in the
host's sops file under `keys/secureboot`.

## Turning it on for a host

1. `just secure-boot-keys <host>` creates the keys on the host and backs them
   up. Commit nix-secrets. On impermanent hosts the keys are also copied to
   the persist folder, which lanzaboote reads them from, so a reboot before
   step 2 doesn't lose them.
2. Set `secureBoot.enable = true;` in the host's `${namespace}` block and
   rebuild. `sbctl verify` on the host should list the boot files as signed.
3. Reboot into the firmware setup and put Secure Boot into setup mode (reset
   or erase the keys, but keep the DBX if the firmware offers that).
4. Boot normally and run `just secure-boot-enroll <host>`. sbctl reads the TPM
   event log and refuses if option ROMs (GPU, NIC firmware) need Microsoft's
   keys. In that case run `just secure-boot-enroll <host> 1`.
5. Reboot into the firmware, turn Secure Boot on, and set a firmware password.
   `bootctl status` should show `Secure Boot: enabled (user)`.

## Things to know

- systemd-boot's `extraEntries` don't apply, so `just pin` writes the pinned
  generation as one signed file, `/boot/EFI/Linux/pinned-stable.efi`, through
  the host's `pin-boot-entry`. It holds the initrd from the store without its
  secrets, so a host booted from it is unlocked at the keyboard. Pinning again
  replaces it; to drop it, delete the file and run
  `sbctl remove-file /boot/EFI/Linux/pinned-stable.efi`.
- `just secure-boot-keys` offers to remove the PK and KEK private keys from
  the host once it has checked they match the sops backup. Only the db key is
  needed to sign rebuilds; `just secure-boot-enroll` puts PK and KEK back from
  sops while it runs and removes them again afterwards.
- A firmware update can reset the Secure Boot keys to the factory ones. The
  host then won't boot its own files until Secure Boot is turned off or the
  keys are enrolled again (step 3 onwards).
- To go back, turn Secure Boot off in the firmware; the host keeps booting.
- Live USBs and the NixOS ISO aren't signed with the host's keys. Turn Secure
  Boot off in the firmware to boot one, and back on afterwards.
- Restoring lost keys from the backup:
  `sops -d --extract '["keys"]["secureboot"]' sops/<host>.yaml | base64 -d | sudo tar -xz -C /var/lib/sbctl`

# Setting up a host's machine keys

The commands, in order, for a host with a TPM. Each asks before it changes
anything and can be re-run.

1. `just tpm-enroll <host>`: TPM ssh keys (backup, builder), the nix signing
   key, and the TPM-sealed sops key. Follow what it prints about other hosts
   to rebuild and `just oath-keys`.
2. `just secure-boot-keys <host>`, then the steps under "Turning it on for a
   host" above.
