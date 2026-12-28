# TPM-held SSH keys

Machine keys that used to be private key files deployed from sops (for now
the borg backup key, `keys/ssh/borg` -> `/root/.ssh/id_borg`) are created
inside the host's TPM instead. The private half never exists outside the TPM,
so it can't be decrypted from nix-secrets, copied off the disk or out of a
backup.

Module: `modules/hosts/tpm-ssh-keys.nix`, on by default on every host with
`fidgetingbits.services.backup.enable` (oedo, onyx, ooze, oppo, ossa, moth,
myth). Set `fidgetingbits.tpmSshKeys.enable = false;` to keep using the sops key.

## How it works

For each key (`fidgetingbits.tpmSshKeys.keys.<name>`, e.g. `backup`):

- `tpm-ssh-keygen-<name>.service` runs at boot and, if
  `<persist>/etc/ssh/tpm/<name>/key.tpm` doesn't exist yet, creates an RSA key
  in the TPM (3072 bits, or 2048 on TPMs that only support that). It writes
  `key.tpm` (a TPM-wrapped blob, useless on any other machine) and `key.pub`.
- `ssh-tpm-agent-<name>.service` serves only that key on
  `/run/ssh-tpm-agent-<name>/agent.sock`.
- The key is only *used* once its public half is committed as
  `keys/<host>/tpm/<name>.pub` in nix-secrets. Until then the host keeps using the old
  sops key. That way the client switch and the server-side authorization
  (moth/myth pick up their peer's key from that file) land in one commit.

TPM keys can't be created offline the way sops keys are, so each new key needs
one round trip: deploy, fetch the .pub, commit, deploy again.

ssh-tpm-agent only supports RSA and ECDSA keys. RSA is used rather than the
NIST curves. No consumer TPM does post-quantum signatures yet; revisit when
TPM firmware or ssh-tpm-agent adds ML-DSA.

## New host bring-up

`just tpm-enroll <host>` runs the steps below in one go once the host's full
config is running (bootstrap-nixos offers it after the first rebuild, as
`just post-bootstrap`). It asks before each step, so it can be re-run.

Nothing changes in the minimal/bootstrap install: the key is created on the
first boot of the full config, after `/persist` exists.

Paths below use `/persist`; on hosts without impermanence (onyx) the keys
are in `/etc/ssh/tpm` instead.

1. Install as usual (docs/INSTALL.md) with `fidgetingbits.services.backup.enable = true;`
   in the host config. The sops `keys/ssh/borg` secret is still deployed at
   this point, so backups work as before.
2. Check the key was created:
   ```sh
   ssh <host> systemctl status tpm-ssh-keygen-backup ssh-tpm-agent-backup
   ```
   If the keygen unit was skipped, `/dev/tpmrm0` is missing: enable the TPM
   (fTPM/PTT on AMD/Intel) in the firmware setup.
3. Fetch the public key into the repo:
   ```sh
   just tpm-pubkeys <host>     # writes and git-adds ../nix-secrets/keys/<host>/tpm/backup.pub
   ```
4. Authorize the key on the servers the host backs up to:
   - moth/myth: automatic for each other (via `backup-server`). For any other
     host that borgs to them, add the key to `backup-target.clients` in
     `hosts/{moth,myth}/backup.nix`.
   - oath (Synology, not managed here): after step 5's nix-secrets commit, run
     `just oath-keys` (`--dry-run` first to see the block). It writes every
     `keys/*/tpm/backup.pub` into a marked block of borg's `authorized_keys`,
     each limited to `borg serve` on its own repo (ossa: any repo; ooze: no
     limit, as `mirror-oath-backups` runs a script there). Lines outside the
     block are kept, and the old file is saved as `authorized_keys.bak.<time>`.
5. Commit in nix-secrets and run `just update-nix-secrets <host>` for the host
   and for moth/myth, then deploy the **servers first** and the host afterwards. The
   host stops deploying `/root/.ssh/id_borg` in the same switch; delete the
   leftover file if it's not on tmpfs.
6. Test: `sudo borg-backup-list` on the host.

## Rebuilds and reinstalls

- A normal rebuild or `nixos-rebuild switch` keeps the key: `key.tpm` lives in
  `/persist`, and the TPM's storage hierarchy survives reboots and rebuilds.
- Reinstall that keeps `/persist` (or restores it from backup) on the same
  machine: the key keeps working, nothing to do.
- Reinstall that wipes `/persist`, a new machine, a motherboard swap, or a
  TPM clear (some firmware updates and "reset security settings" do this):
  the old key is gone for good. If `key.tpm` is still there (a TPM clear),
  delete it first as in "Rotating a key", since the keygen unit only makes a
  key when none exists. Until you redo steps 3 to 5 above, backups fail with a
  publickey error. To go back to the sops key in the meantime, remove (or
  `git mv` away) nix-secrets `keys/<host>/tpm/backup.pub` and redeploy.

## Rotating a key

```sh
ssh <host> 'sudo rm /persist/etc/ssh/tpm/backup/key.tpm /persist/etc/ssh/tpm/backup/key.pub \
  && sudo systemctl restart tpm-ssh-keygen-backup ssh-tpm-agent-backup'
just tpm-pubkeys <host>
```

Then steps 4 and 5 above (`just oath-keys` replaces the old key on oath), and
remove any `backup-target.clients` entry for the old key.

## Using a key by hand

```sh
sudo ssh -o IdentityAgent=/run/ssh-tpm-agent-backup/agent.sock -o IdentitiesOnly=yes \
  -i /persist/etc/ssh/tpm/backup/key.pub borg@oath
```

`fidgetingbits.services.backup.borgSshArgs` holds these options for scripts.
`mirror-oath-backups` on ooze forwards its agent to oath, so oath can rsync
to moth with ooze's key without the key being copied there.

## Retiring the sops key

Once every TPM host has its `.pub` committed and deployed, `keys/ssh/borg` is
no longer needed: remove it from each host's sops file. Remove the hosts' old
public keys from oath's `authorized_keys` (outside the `just oath-keys` block)
and from `backup-target.clients` where they're listed.

## Builder key

Hosts with `distributed-builds` also get a `builder` key. A host only offloads
builds once both of its keys are in nix-secrets, and until then it builds
locally (with an evaluation warning):

1. `just tpm-pubkeys <host>` fetches the TPM builder key (with the backup key).
2. `just nix-signing-key <host>` creates the signing key.
3. Commit in nix-secrets, rebuild the builders, then rebuild the client.

The client logs in over `ssh-ng` as the unprivileged `builder` user and signs
what it builds locally. Builders only accept paths signed by a client key or
substituted from a trusted cache. Builders ignore a host in
`remote-builder.clients` until both of its keys are committed.

Builders sign what they build too, once they have their own signing key
(`just nix-signing-key <builder>`, then rebuild every builder), and trust each
other's keys (`remote-builder.peers`: oedo and oppo). Without that, an output one builder
sent back can't be passed to another builder as an input. Paths already in a
client's store from before can be signed once with
`sudo nix store sign --all -k /run/secrets/keys/nix-signing`.

## Sops host key

Hosts with `tpmSopsKey.enable` get a post-quantum age key sealed by their TPM
(`systemd-creds`, no PCRs) in `<persist>/etc/sops/tpm/age.cred`. Activation
unseals it to `/run/sops-age/key` for sops-nix. The ssh host key stays a
decryption key too, so the switch is in two steps:

1. Rebuild the host. `sops-tpm-keygen` creates the key on first start.
2. `just tpm-pubkeys <host>` fetches `sops-age.pub` too. Commit in
   nix-secrets, then rebuild the host, so it reads the TPM key.
3. `just sops-tpm-recipient <host>` makes the TPM key the host's `.sops.yaml`
   recipient in place of the ssh host key and rekeys every file (YubiKey).
   Commit, then rebuild the host.

After step 3 a copy of the disk, including the ssh host key, no longer
decrypts the host's secrets.

If the credential can't be opened (TPM cleared, or a reinstall that wiped
`/persist`), the host still boots, but without its sops secrets.
`sops-tpm-keygen` creates a new key on the next boot. You can still log in
with your YubiKey, and sudo should work over `ssh -A` through pam_rssh. Then
re-enroll with steps 2 and 3. For a reinstall, bootstrap sets the host
back to its ssh host key, so start again from step 1.
