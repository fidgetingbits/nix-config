# Shared setup for the two storage servers (myth and moth) that hold each
# other's borg backups and mirror each other's backup folders.
#
# Each host only sets what actually differs: its peer, its users, and times.
{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.services.backup-server;
  inherit (config.hostSpec) domain hostName;
  storage = "/mnt/storage";
  name = user: config.users.users.${user}.name;
  group = user: config.users.users.${user}.group;

  # Keys a user's own machines back up with, kept out of keys/ so they aren't
  # added as normal logins. They can only reach the user's backup folder.
  backupKeyClients =
    user:
    let
      dir = lib.custom.relativeToRoot "hosts/common/users/${user}/backup-keys";
    in
    lib.optionals (lib.pathExists dir) (
      map (file: {
        name = "${user}-${lib.removeSuffix ".pub" (baseNameOf file)}";
        inherit user;
        key = lib.readFile file;
      }) (lib.filesystem.listFilesRecursive dir)
    );

  # Frees the space of pruned archives in the repos under backup/<user>/<host>.
  # Clients prune but can't compact. Runs as each repo's owner; compact doesn't
  # need the repo key. The copies under mirror/ are left alone: they follow the
  # peer's repos, which the peer compacts.
  borg-compact = pkgs.writeShellApplication {
    name = "borg-compact";
    runtimeInputs = [
      pkgs.borgbackup
      pkgs.coreutils
      pkgs.findutils
      pkgs.util-linux
    ];
    text = ''
      if [ "$(id -u)" -ne 0 ]; then
        exec sudo "$0" "$@"
      fi
      status=0
      df -h ${storage}
      while IFS= read -r -d "" config; do
        repo=$(dirname "$config")
        [ -d "$repo/data" ] || continue
        owner=$(stat -c %U "$repo")
        base="/var/cache/borg-compact/$owner"
        install -d -m 0700 -o "$owner" "$base"
        echo "Compacting $repo as $owner"
        if ! runuser -u "$owner" -- env BORG_BASE_DIR="$base" BORG_RELOCATED_REPO_ACCESS_IS_OK=yes \
          borg compact --lock-wait 3600 "$repo"; then
          echo "FAILED: $repo"
          status=1
        fi
      done < <(find ${storage}/backup -mindepth 3 -maxdepth 3 -name config -type f -print0)
      df -h ${storage}
      exit "$status"
    '';
  };
  peerTpmKey = lib.custom.tpmPublicKey cfg.peer "backup";
in
{
  options.${namespace}.services.backup-server = {
    enable = lib.mkEnableOption "the shared borg backup + mirror storage server setup";

    peer = lib.mkOption {
      type = lib.types.str;
      example = "moth";
      description = "Host name of the other storage server, used for both borg backups and mirroring.";
    };

    owner = lib.mkOption {
      type = lib.types.str;
      example = "aa";
      description = "User whose ${storage}/backup/<owner> folder holds this host's own borg backups.";
    };

    users = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = ''
        Users that get a ${storage}/backup/<user> folder. Each one except the
        owner also gets a ~/backup symlink to it through Home Manager.
      '';
    };

    backupTime = lib.mkOption {
      type = lib.types.str;
      example = "*-*-* 04:30:00";
      description = "Local start time of the borg backup of this host to the peer. Keep it roughly in sync with the peer.";
    };

    compactTime = lib.mkOption {
      type = lib.types.str;
      default = "*-*-01 12:00:00";
      description = ''
        When to run borg-compact on the repos this host holds. Pick a time
        outside the backup and mirror windows; it waits up to an hour for a
        repo lock.
      '';
    };

    mirror = {
      time = lib.mkOption {
        type = lib.types.str;
        example = "*-*-* 4:00:00";
        description = "Local time to mirror this host's backup folders to the peer.";
      };
      leafs = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "See services.mirror-backups.folders.source.leafs.";
      };
      collections = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "See services.mirror-backups.folders.source.collections.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [
      pkgs.borgbackup
      borg-compact
    ];

    systemd.services.borg-compact = {
      description = "Free space from pruned archives in local borg repos";
      unitConfig.RequiresMountsFor = [ storage ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = lib.getExe borg-compact;
        Nice = 19;
        IOSchedulingClass = "idle";
      };
    };
    systemd.timers.borg-compact = {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = cfg.compactTime;
        Persistent = true;
      };
    };

    systemd.tmpfiles.rules = [
      # d+ will fix up perms if they go bad
      "d+ ${storage}/backup/ 2770 ${name "borg"} ${group "borg"} -"
      "d+ ${storage}/mirror/ 2770 ${name "borg"} ${group "borg"} -"
    ]
    # In some cases the borg user is used to back up to these folders, so it needs user access
    ++ map (u: "d ${storage}/backup/${u} 0770 ${name u} ${group u} -") cfg.users;

    # The rules above live on the storage array, so wait for it
    systemd.services.systemd-tmpfiles-setup = {
      after = [ "mnt-storage.mount" ];
      requires = [ "mnt-storage.mount" ];
    };

    home-manager.users = lib.genAttrs (lib.remove cfg.owner cfg.users) (u: {
      systemd.user.tmpfiles.rules = [ "L+ %h/backup - - - - ${storage}/backup/${u}/" ];
    });

    ${namespace}.services = {
      # Warn before the array is full, and say what to do. Freed space only shows
      # up once the btrbk snapshots that still hold it expire.
      monit.usage.fileSystem.fileSystems.storage = {
        path = lib.mkDefault storage;
        limit = lib.mkDefault "80%";
        advice = lib.mkDefault ''
          This host holds borg backups and mirrors. To free space:
          1. sudo borg-compact, to free what pruned archives still use.
          2. Space held by btrbk snapshots only comes back as they expire, see
             sudo btrfs subvolume list /mnt/btr-storage and the retention in
             backup-target.snapshots.retention.
          3. Check sudo du -sh ${storage}/backup/*/* ${storage}/mirror/*/* for a repo that grew.
          See docs/backup-disk-space.md in nix-config.
        '';
      };
      backup-target = {
        enable = true;
        # Peers back up into <storage>/backup/<owner>/<host>, see backup below
        repoDir = "${storage}/backup/${cfg.owner}";
        clients =
          lib.concatMap backupKeyClients cfg.users
          # The peer's TPM backup key, once fetched (see docs/tpm-ssh-keys.md)
          ++ lib.optional (peerTpmKey != null) {
            name = "${cfg.peer}-tpm";
            host = cfg.peer;
            key = peerTpmKey;
          };
      };
      mirror-backups = {
        enable = true;
        inherit (cfg.mirror) time;
        server = "${cfg.peer}.${domain}";
        notify.to = config.hostSpec.email.${hostName}.backups;
        folders = {
          destination = "${storage}/mirror";
          source = {
            base = "${storage}/backup";
            inherit (cfg.mirror) leafs collections;
          };
        };
      };
      backup = {
        enable = true;
        borgBackupStartTime = cfg.backupTime;
        borgServer = "${cfg.peer}.${domain}";
        borgRemotePath = "/run/current-system/sw/bin/borg";
        borgBackupPath = "${storage}/backup/${cfg.owner}";
        borgNotifyTo = config.hostSpec.email.${hostName}.backups;
      };
    };
  };
}
