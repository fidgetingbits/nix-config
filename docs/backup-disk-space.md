# Disk space on the backup servers (moth, myth)

moth and myth each hold three things on `/mnt/storage`:

- `backup/<user>/<host>`: borg repos that hosts back up into directly (the
  peer server, ta's machines).
- `mirror/...`: rsync copies of the peer's `backup/` folder and of oath's
  backups (via mirror-oath-backups on ooze).
- `@snapshots` (under `/mnt/btr-storage`): read-only btrfs snapshots of the
  whole storage subvolume, taken daily by btrbk (`backup-target.snapshots`).

## How space is used and freed

1. **Prune** (client side): each client's backup script runs `borg prune`
   after `borg create`. That only marks old archives deleted. It frees no
   disk space by itself.
2. **Compact** (server side): `borg compact` rewrites segments to drop the
   data of pruned archives. Clients can't run it through the forced command,
   so `borg-compact` runs on moth and myth, monthly (`backup-server.compactTime`,
   default the 1st at 12:00). It compacts every repo under `backup/*/*`, as the
   repo's owner, and needs no repo passphrase.
   Run it by hand with `sudo borg-compact`, or
   `sudo systemctl start borg-compact` to run it as the service.
3. **Snapshots**: compacted-away data is still held by every btrbk snapshot
   taken before the compact, so the space only comes back once those snapshots
   expire (`backup-target.snapshots.retention`, default `14d 4w`, so up to about
   a month). That's why the storage alert fires at 80%, not 90%.
4. **Mirrors**: `mirror/` copies are not compacted here. They follow the peer's
   repos with `rsync --delete`, so they shrink after the peer compacts and the
   next mirror runs.
5. **oath**: `compact-oath-backups` on ooze does the same for oath's repos
   (mirrored under `mirror/aa/`), on the 1st at 12:00. It compacts every repo
   in `/volume1/backups` over ssh, then mirrors to moth, and emails the result.
   The nightly mirror skips itself while it runs. Run it by hand on ooze with
   `sudo systemctl start --no-block compact-oath-backups`. A host that backs up
   while its own repo is being compacted fails that backup with a lock error,
   and the next one works again.

## When the 80% alert fires

monit on moth and myth checks `/mnt/storage` and emails at 80% with these
steps:

1. `sudo borg-compact`, then check `df -h /mnt/storage`.
2. If that's not enough, look at the snapshots:
   `sudo btrfs subvolume list /mnt/btr-storage`. To get space back sooner,
   delete the oldest ones with
   `sudo btrfs subvolume delete /mnt/btr-storage/@snapshots/@storage.<date>`,
   keeping at least the last few days.
3. Find what grew: `sudo du -sh /mnt/storage/backup/*/* /mnt/storage/mirror/*/*`.
   A client with a broken prune, a new large path, or a failed
   compact are the usual causes.
4. For a client whose prune isn't running, check its `borg-backup` service
   and `BORG_EXPIRY`.

## Append-only (not enabled)

`backup-target.appendOnly = true` makes `borg serve` refuse to really delete
anything, so a compromised client can't destroy its own history. Client prunes
then only take effect after a server-side compact, which `borg-compact`
already does, but you'd want to look over the repo's transaction log
before compacting. See the borg docs on append-only mode.
