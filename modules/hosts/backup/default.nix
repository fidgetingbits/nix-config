# FIXME(backup): Backups can silently fail if the exclusive.lock is not removed from a failed backup
#                probably need a script to verify from a list if the lock is held, because backup itself
#                will not return an error code if it fails to acquire the lock. Probably shouldn't auto
#                break the lock, but should notify the user that the lock is held and they should break it
# ❯ sudo borg-backup-list
# Failed to create/acquire the lock /.cache/borg/34c1f55fdbfea2f94c932b089804f1cd0b3cca2f5294ef46383fe002a324539e/lock.exclusive (timeout).
{
  inputs,
  pkgs,
  lib,
  config,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.services.backup;
  tpmCfg = config.${namespace}.tpmSshKeys;
  # Use the TPM-held key once its public half has been fetched into the repo
  # (`just tpm-pubkeys <host>`), so the switch lands together with the commit
  # that authorizes it on the servers.
  useTpmKey = tpmCfg.enable && lib.custom.tpmPublicKey config.networking.hostName "backup" != null;
  hasImpermanence = config.introdus.impermanence.enable;

  # Without it, a connection that dies mid-transfer keeps the job running forever, and
  # the timer doesn't start a second one
  sshKeepAlive = "-oServerAliveInterval=60 -oServerAliveCountMax=10";

  hostName = config.networking.hostName;
  sopsFolder = (lib.toString inputs.nix-secrets) + "/sops";
  homeBase = "/home";
  homeDirectory = config.hostSpec.home;
  rootHome = config.users.users.root.home;
  excludes = lib.flatten [
    "**/.direnv"
    "**/.cache"
    "**/.npm"
    "**/.npm-global"
    "**/.node-gyp"
    "**/.yarn"
    "**/.pnpm-store"
    "**/.m2"
    "**/.gradle"
    "**/.opam"
    "**/.clangd"
    # Python
    "**/*.pyc"
    # Rust
    "**/.cargo"
    "**/.rustup"
    "**/target" # FIXME(borg): This might be too aggressive
    # Nix
    "**/result"
    # Lua
    "**/.luarocks"
    # /home/*/<foo> entries
    (lib.map (path: "${homeBase}/${path}") [
      # Common home cache files/directories
      # "*/.mozilla/firefox/*/storage"
      "*/Android"
      "*/mount"
      "*/mnt"
      "*/.cursorless"
      # Go
      "*/go/pkg"
    ])
    # FIXME: These can just maybe go into a .lst file with the other exclude lists

    # Root folders, these only matter on non-impermanence systems
    "/dev"
    "/proc"
    "/sys"
    "/var/run"
    "/run"
    "/lost+found"
    "/mnt"

    # FIXME(borg): To double check
    "/var/lib/lxcfs"

    # System cache files/directories
    "/var/lib/containerd"
    "/var/lib/docker/"
    "/var/lib/systemd"
    # FIXME(borg): The llama-swap -hf models download into here... not sure if we want them backed up?
    "/var/cache"
    "/var/tmp"
  ];
  borgExcludesFile = pkgs.writeText "borg-excludes.lst" (
    lib.concatMapStrings (s: s + "\n") (excludes ++ cfg.borgExcludes)
  );

in
{
  options.${namespace}.services.backup = {
    enable = lib.mkEnableOption "Enable borg-based backup tooling";
    enableService = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Enable the borg backup service";
    };
    borgUser = lib.mkOption {
      type = lib.types.str;
      default = "borg";
      description = "The user to run the borg backup as";
    };
    borgServer = lib.mkOption {
      type = lib.types.str;
      default = "oath";
      description = "The borg server to backup to";
    };
    borgPort = lib.mkOption {
      type = lib.types.int;
      default = config.hostSpec.networking.ports.tcp.ssh;
      description = "The ssh port to use for the borg server";
    };
    borgBackupPath = lib.mkOption {
      type = lib.types.str;
      default = "/volume1/backups";
      description = "The path on the borg server to store backups";
    };
    borgSshKey = lib.mkOption {
      type = lib.types.str;
      default = if useTpmKey then tpmCfg.keys.backup.publicKey else "${rootHome}/.ssh/id_borg";
      defaultText = lib.literalExpression "the TPM backup key's .pub once fetched, else /root/.ssh/id_borg";
      description = "The ssh key to use for borg and backup mirroring";
    };
    borgSshAgent = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = if useTpmKey then tpmCfg.keys.backup.socket else null;
      defaultText = lib.literalExpression "the TPM backup key's agent socket once its .pub is fetched, else null";
      description = "ssh-agent socket holding borgSshKey. null means borgSshKey is a private key file.";
    };
    borgSshArgs = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default =
        "-i ${cfg.borgSshKey} -oIdentitiesOnly=yes ${sshKeepAlive}"
        + lib.optionalString (cfg.borgSshAgent != null) " -oIdentityAgent=${cfg.borgSshAgent}";
      description = "ssh options selecting the backup key, for scripts that ssh to backup servers";
    };
    borgNotifyFrom = lib.mkOption {
      type = lib.types.str;
      default = config.hostSpec.email.notifier;
      description = "The email address that msmtp notifications will be sent from";
    };
    borgNotifyTo = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ config.hostSpec.email.admin ];
      description = "The email address that msmtp notifications will be sent to";
    };
    borgRemotePath = lib.mkOption {
      type = lib.types.str;
      default = "/usr/local/bin/borg";
      description = "The borg binary path on the borg server";
    };
    borgMountDir = lib.mkOption {
      type = lib.types.str;
      default = "${homeDirectory}/mount/backup";
      description = "The directory to mount backups to";
    };
    borgCacheDir = lib.mkOption {
      type = lib.types.str;
      default = "${config.hostSpec.persistFolder}/.cache/borg";
      description = "The cache directory for borg";
    };
    borgBackupPaths = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "${homeDirectory}" ];
      description = "The paths on host to backup";
    };
    borgBackupName = lib.mkOption {
      type = lib.types.str;
      default = "${config.networking.hostName}-$(date +%Y-%m-%d_%H-%M)";
      description = "The name of the backup";
    };
    borgBtrfsVolume = lib.mkOption {
      type = lib.types.str;
      default = "/dev/mapper/encrypted-nixos";
      description = "The btrfs volume containing the subvolume backup";
    };
    borgBtrfsSubvolume = lib.mkOption {
      type = lib.types.str;
      default = "@persist";
      description = "The btrfs subvolume to mount and backup";
    };
    borgBackupExpiryDaily = lib.mkOption {
      type = lib.types.int;
      default = 7;
      description = "The number of daily backups to keep";
    };
    borgBackupExpiryWeekly = lib.mkOption {
      type = lib.types.int;
      default = 4;
      description = "The number of weekly backups to keep";
    };
    borgBackupExpiryMonthly = lib.mkOption {
      type = lib.types.int;
      default = 6;
      description = "The number of monthly backups to keep";
    };
    borgBackupExpiryYearly = lib.mkOption {
      type = lib.types.int;
      default = 3;
      description = "The number of yearly backups to keep";
    };
    borgBackupStartTime = lib.mkOption {
      type = lib.types.str;
      default = "*-*-* 00:00:00";
      description = "The time to start the backup";
    };
    borgBackupLogPath = lib.mkOption {
      type = lib.types.str;
      default = "${rootHome}/backup.log";
      description = "The log location for the backup";
    };
    borgExcludes = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "A list of extra paths to exclude from the backup";
    };
  };

  config = lib.mkIf cfg.enable (
    let
      writeSudoApplication =
        {
          name,
          runtimeInputs ? [ ],
          needsPassphrase ? true,
          text,
        }:
        pkgs.writeShellApplication {
          inherit name;
          runtimeInputs = runtimeInputs ++ lib.optional needsPassphrase pkgs.sops;
          text = ''
            # Re-execute with sudo if not already root.
            # -E preserves the user's environment variables (BORG_HOST, etc.)
            if [ "$(id -u)" -ne 0 ]; then
              ${lib.optionalString needsPassphrase shellScriptSopsPassphrase}
              exec sudo -E "$0" "$@"
            fi
            ${lib.optionalString needsPassphrase shellScriptCheckPassphrase}

            ${text}
          '';
        };
      shellScriptHelpers = lib.readFile ./backup-helpers.sh;

      # Runs before sudo, because the YubiKey age identities that can decrypt
      # another host's secrets are only set up for the user.
      shellScriptSopsPassphrase =
        # bash
        ''
          passphrase_host="''${BORG_PASSPHRASE_HOST:-''${BORG_HOST:-${hostName}}}"
          if [ -z "''${BORG_PASSPHRASE:-}" ] && [ "$passphrase_host" != "${hostName}" ]; then
            sops_file="${sopsFolder}/$passphrase_host.yaml"
            if [ ! -f "$sops_file" ]; then
              echo "ERROR: No sops file for $passphrase_host ($sops_file)" >&2
              echo "NOTE: Set BORG_PASSPHRASE_HOST to the host whose passphrase the repo uses, or set BORG_PASSPHRASE" >&2
              exit 1
            fi
            echo "Reading the borg passphrase of $passphrase_host from sops (may need a YubiKey touch)" >&2
            if ! BORG_PASSPHRASE=$(sops decrypt --extract '["passwords"]["borg"]' "$sops_file"); then
              echo "ERROR: Couldn't read the borg passphrase of $passphrase_host from sops" >&2
              exit 1
            fi
            export BORG_PASSPHRASE
          fi
        '';
      shellScriptCheckPassphrase =
        # bash
        ''
          if [ -z "''${BORG_PASSPHRASE:-}" ]; then
            passphrase_host="''${BORG_PASSPHRASE_HOST:-''${BORG_HOST:-${hostName}}}"
            if [ "$passphrase_host" != "${hostName}" ]; then
              echo "ERROR: The borg passphrase of $passphrase_host can't be read from sops as root" >&2
              echo "NOTE: Run this without sudo, or set BORG_PASSPHRASE" >&2
              exit 1
            fi
            if [ -f /etc/borg/passphrase ]; then
              BORG_PASSPHRASE=$(cat /etc/borg/passphrase)
              export BORG_PASSPHRASE
            fi
          fi
          if [ -z "''${BORG_PASSPHRASE:-}" ]; then
            echo "ERROR: No BORG_PASSPHRASE set, exiting."
            echo "NOTE: If you didn't set it yourself, it means /etc/borg/passphrase wasn't setup by sops"
            exit 1
          fi
        '';

      # See borg-backup-help tool to dump a summary of these
      shellScriptOptionHandling =
        # bash
        ''
          BORG_USER="''${BORG_USER:-${cfg.borgUser}}"
          BORG_SERVER="''${BORG_SERVER:-${cfg.borgServer}}"
          BORG_PORT="''${BORG_PORT:-${toString cfg.borgPort}}"
          BORG_HOST="''${BORG_HOST:-${config.networking.hostName}}"
          BORG_REMOTE_REPO="''${BORG_REMOTE_REPO:-${cfg.borgBackupPath}/$BORG_HOST}"
          #shellcheck disable=SC2304
          BORG_REMOTE="''${BORG_SERVER}:''${BORG_REMOTE_REPO}"
          export BORG_REMOTE # shutup shellcheck
          BORG_SSH_KEY="''${BORG_SSH_KEY:-${cfg.borgSshKey}}"
          BORG_SSH_AGENT="''${BORG_SSH_AGENT:-${
            lib.optionalString (cfg.borgSshAgent != null) cfg.borgSshAgent
          }}"
          BORG_REMOTE_PATH="''${BORG_REMOTE_PATH:-${cfg.borgRemotePath}}"
          BORG_BACKUP_NAME="''${BORG_BACKUP_NAME:-${cfg.borgBackupName}}"
          BORG_BACKUP_PATHS="''${BORG_BACKUP_PATHS:-${lib.concatStringsSep " " cfg.borgBackupPaths}}"
          if [ -v BORG_TRACE ]; then
            set -x
          fi

          # Export variables not used directly in script, or only used in some scripts
          export BORG_BTRFS_VOLUME="''${BORG_BTRFS_VOLUME:-${cfg.borgBtrfsVolume}}"
          export BORG_BTRFS_SUBVOLUME="''${BORG_BTRFS_SUBVOLUME:-${cfg.borgBtrfsSubvolume}}"

          export BORG_RSH="ssh -i $BORG_SSH_KEY -oIdentitiesOnly=yes ''${BORG_SSH_AGENT:+-oIdentityAgent=$BORG_SSH_AGENT} -l$BORG_USER -oport=$BORG_PORT -oUpdateHostKeys=no ${sshKeepAlive}"
          export BORG_EXPIRY="--keep-daily=${toString cfg.borgBackupExpiryDaily} \
            --keep-weekly=${toString cfg.borgBackupExpiryWeekly} \
            --keep-monthly=${toString cfg.borgBackupExpiryMonthly} \
            --keep-yearly=${toString cfg.borgBackupExpiryYearly}"
          export BORG_CACHE_DIR="''${BORG_CACHE_DIR:-${cfg.borgCacheDir}}"
          if [ ! -d "$BORG_CACHE_DIR" ]; then
            mkdir -p "$BORG_CACHE_DIR"
          fi

          # Non-variable options
          export BORG_RELOCATED_REPO_ACCESS_IS_OK=yes
          export BORG_UNKNOWN_UNENCRYPTED_REPO_ACCESS_IS_OK=yes
        '';

      shellScriptEmail =
        let
          recipients = lib.concatStringsSep ", " cfg.borgNotifyTo;
        in
        # bash
        ''
          function email_results() {
            SUBJECT="''${1:-Backup}"
            exec msmtp -t <<EOF
          To: ${recipients}
          From:${cfg.borgNotifyFrom}
          Subject: [$BORG_HOST: backup] $(date +%Y-%m-%d_%H-%M) $SUBJECT

          $(cat "$LOGFILE")
          EOF
          }
        '';

      # Keeps track of what went wrong in a backup, so the mail and the exit code can tell
      shellScriptResult =
        # bash
        ''
          LOGFILE="${cfg.borgBackupLogPath}"
          # Backups of other hosts can run at the same time as our own
          if [ "$BORG_HOST" != "${hostName}" ]; then
            LOGFILE="''${LOGFILE%.log}-$BORG_HOST.log"
          fi

          BACKUP_WARNED=""
          BACKUP_FAILED=""

          # Usage: borg_step <borg args>. Only returns non-zero if borg failed, not when it
          # finished with warnings, like a file that changed while it was being read.
          function borg_step() {
            local rc=0
            borg "$@" || rc=$?
            case $rc in
              0) return 0 ;;
              1 | 1[01][0-9] | 12[0-7])
                echo "borg $1 finished with warnings (exit code $rc)"
                BACKUP_WARNED=1
                return 0
                ;;
              *)
                echo "borg $1 FAILED (exit code $rc)"
                BACKUP_FAILED=1
                return 1
                ;;
            esac
          }

          # Prunes, unless this backup is bad. A job that keeps making bad backups would
          # otherwise push out the good ones.
          function prune_backups() {
            if grep -q "^Number of files: 0$" "$LOGFILE"; then
              echo "FAILED: the backup is empty"
              BACKUP_FAILED=1
            fi
            if [ -n "$BACKUP_FAILED" ]; then
              echo "Not pruning older backups"
              return
            fi
            # NOTE: --glob-archives works like a tag, so we can rename pinned backups with a none matching prefix like pinned-...
            #shellcheck disable=SC2086
            borg_step prune --remote-path "$BORG_REMOTE_PATH" -v --list "$BORG_REMOTE" --glob-archives "$BORG_HOST-*" $BORG_EXPIRY || true
          }

          function finish_backup() {
            if [ -n "$BACKUP_FAILED" ]; then
              cat "$LOGFILE" >&2
              (email_results "Backup FAILED")
              exit 1
            elif [ -n "$BACKUP_WARNED" ]; then
              email_results "Backup finished with warnings"
            else
              email_results "Backup succeeded"
            fi
          }
        '';

      shellScriptCheckLock =
        # bash
        ''
          if ! ${lib.getBin borg-backup-list}/bin/borg-backup-list > /dev/null 2>"$LOGFILE"; then
            reason="the repo can't be opened"
            if grep -q "Failed to create/acquire the lock" "$LOGFILE"; then
              # For now we don't auto-break the lock, but notify the user to do so
              #borg-backup-break-lock
              echo "Run borg-backup-break-lock to break the lock" >> "$LOGFILE"
              reason="lock acquisition failure"
            fi
            cat "$LOGFILE" >&2
            (email_results "Backup failed: $reason")
            exit 1
          fi
          echo > "$LOGFILE"
        '';

      borg-backup-test-email = pkgs.writeShellApplication {
        name = "borg-backup-test-email";
        runtimeInputs = [ pkgs.msmtp ];
        text =
          # bash
          ''
            TOOL_DESCRIPTION="Test borg script email sending function"
            ${shellScriptHelpers}
            ${shellScriptEmail}
            LOGFILE=$(mktemp)
            echo "Test backup from $(hostname)" >"$LOGFILE"
            email_results
          '';
      };

      borg-backup-btrfs-subvolume = writeSudoApplication {
        name = "borg-backup-btrfs-subvolume";
        runtimeInputs = [
          pkgs.borgbackup
          pkgs.btrfs-progs
          pkgs.nettools
          pkgs.mount
          pkgs.umount
          pkgs.msmtp
          borg-backup-init
          borg-backup-list
        ];
        text =
          # bash
          ''
            TOOL_DESCRIPTION="Use borg to backup a btrfs subvolume"
            ${shellScriptOptionHandling}
            ${shellScriptHelpers}
            ${shellScriptEmail}
            parse_args "0" "$@"
            ${shellScriptResult}

            # Configure a new backup if one doesn't already exist
            # Redirect errors to avoid confusing with constant "A repo already exists at" spam
            borg-backup-init 2>/dev/null 1>&2 || true

            ${shellScriptCheckLock}

            function borg_backup() {
              TOPDIR=$(mktemp -d)
              if ! mount -t btrfs -o subvol=/ "$BORG_BTRFS_VOLUME" "$TOPDIR"; then
                BACKUP_FAILED=1
                return
              fi

              # Databases change while borg reads them, and files copied at different
              # moments don't add up to a database that opens. A snapshot has all files
              # as of one moment.
              SOURCE="@borg-snapshot"
              if [ -e "$TOPDIR/$SOURCE" ]; then
                # Left behind by an interrupted backup
                btrfs subvolume delete "$TOPDIR/$SOURCE" || true
              fi
              if btrfs subvolume snapshot -r "$TOPDIR/$BORG_BTRFS_SUBVOLUME" "$TOPDIR/$SOURCE"; then
                NESTED=$(btrfs subvolume list -o "$TOPDIR/$BORG_BTRFS_SUBVOLUME" | cut -d" " -f9-)
                if [ -n "$NESTED" ]; then
                  echo "WARNING: Nested subvolumes aren't part of the snapshot, so this backup misses:"
                  echo "$NESTED"
                  BACKUP_WARNED=1
                fi
              else
                echo "WARNING: Couldn't create a snapshot, backing up the files in use instead"
                BACKUP_WARNED=1
                SOURCE="$BORG_BTRFS_SUBVOLUME"
              fi

              MOUNTDIR=$(mktemp -d)
              BACKUP_PATH="$MOUNTDIR/$BORG_BTRFS_SUBVOLUME"
              mkdir -p "$BACKUP_PATH"
              if ! mount -t btrfs -o "subvol=$SOURCE" "$BORG_BTRFS_VOLUME" "$BACKUP_PATH"; then
                umount "$TOPDIR"
                BACKUP_FAILED=1
                return
              fi

              # Borg doesn't let you specify the source parent folder that you
              # want to recover, we enter the temp folder to prevent it from
              # showing up while doing recoveries
              cd "$BACKUP_PATH"
              #shellcheck disable=SC2086
              if borg_step create --remote-path $BORG_REMOTE_PATH -v --stats --exclude-caches "$BORG_REMOTE::$BORG_BACKUP_NAME" $PWD \
                --exclude-if-present .nobackup \
                --exclude-from ${borgExcludesFile}; then
                prune_backups
              fi
              cd -
              umount "$BACKUP_PATH"
              if [ "$SOURCE" != "$BORG_BTRFS_SUBVOLUME" ]; then
                btrfs subvolume delete "$TOPDIR/$SOURCE" || true
              fi
              umount "$TOPDIR"
              rmdir "$BACKUP_PATH" "$MOUNTDIR" "$TOPDIR"
            }
            borg_backup >"$LOGFILE" 2>&1
            finish_backup
          '';
      };

      borg-backup-paths = writeSudoApplication {
        name = "borg-backup-paths";
        runtimeInputs = [
          pkgs.borgbackup
          pkgs.mount
          pkgs.msmtp
          borg-backup-init
          borg-backup-list
        ];
        text =
          # bash
          ''
            TOOL_DESCRIPTION="Use borg to backup a list of paths"
            ${shellScriptOptionHandling}
            ${shellScriptHelpers}
            ${shellScriptEmail}
            parse_args "0" "$@"
            ${shellScriptResult}

            # Configure a new backup if one doesn't already exist
            borg-backup-init 2>/dev/null 1>&2 || true

            ${shellScriptCheckLock}

            # The exclude list, without the entries that would leave out a path we
            # were asked to back up (e.g. a NAS share under ~/mount)
            function excludes() {
                while IFS= read -r exclude; do
                    for path in $BORG_BACKUP_PATHS; do
                        # shellcheck disable=SC2053
                        [[ "$path/" == $exclude/* ]] && continue 2
                    done
                    echo "$exclude"
                done <${borgExcludesFile}
            }

            function borg_backup() {
                for path in $BORG_BACKUP_PATHS; do
                    if [ ! -e "$path" ]; then
                        echo "FAILED: $path does not exist"
                        BACKUP_FAILED=1
                    fi
                done

                # samba mounts that we want to exclude from the backup
                MOUNT_EXCLUDES=()
                for MOUNT in $(mount | grep -i cifs | cut -d" " -f3); do
                    # Unless it's what we're backing up
                    if [[ " $BORG_BACKUP_PATHS " != *" $MOUNT"[/\ ]* ]]; then
                        MOUNT_EXCLUDES+=("--exclude $MOUNT")
                    fi
                done
                # FIXME(borg): Add a check to see if we need to run borg init
                #shellcheck disable=SC2096,SC2068,SC2086
                if borg_step create --remote-path $BORG_REMOTE_PATH -v --stats --exclude-caches "$BORG_REMOTE::$BORG_BACKUP_NAME" \
                  $BORG_BACKUP_PATHS \
                  --exclude-from <(excludes) \
                  ''${MOUNT_EXCLUDES[@]}; then
                  prune_backups
                fi
              }
            borg_backup >"$LOGFILE" 2>&1
            finish_backup
          '';
      };

      borg-backup-mount = writeSudoApplication {
        name = "borg-backup-mount";
        runtimeInputs = [ pkgs.borgbackup ];
        text =
          # bash
          ''
            TOOL_DESCRIPTION="Mount a specified backup to a local directory"
            USAGE="<backup_name>"
            ${shellScriptOptionHandling}
            ${shellScriptHelpers}

            parse_args "1" "$@"
            backup_name="''${POSITIONAL_ARGS[0]}"

            BORG_MOUNT_PATH="''${BORG_MOUNT_PATH:-${cfg.borgMountDir}/$BORG_HOST}/"
            if [ ! -d "$BORG_MOUNT_PATH" ]; then
              mkdir -p "$BORG_MOUNT_PATH"
              echo "Created missing mount directory $BORG_MOUNT_PATH"
            fi

            #shellcheck disable=SC2086
            borg mount --remote-path $BORG_REMOTE_PATH -v "$BORG_REMOTE"::"$backup_name" "$BORG_MOUNT_PATH"
            echo "Backup mounted at $BORG_MOUNT_PATH"
          '';
      };

      borg-backup-umount = writeSudoApplication {
        name = "borg-backup-umount";
        runtimeInputs = [ pkgs.borgbackup ];
        needsPassphrase = false;
        text =
          # bash
          ''
            TOOL_DESCRIPTION="Unmount BORG_BACKUP_NAME backup path (Default: ${cfg.borgMountDir}/${hostName})"
            ${shellScriptOptionHandling}
            ${shellScriptHelpers}

            parse_args "0" "$@"

            BORG_MOUNT_PATH="''${BORG_MOUNT_PATH:-${cfg.borgMountDir}/$BORG_HOST}/"
            if [ ! -d "$BORG_MOUNT_PATH" ]; then
              echo "Mount directory $BORG_MOUNT_PATH does not exist"
              exit 1
            fi

            #shellcheck disable=SC2086
            borg umount "$BORG_MOUNT_PATH"
            echo "Backup unmounted from $BORG_MOUNT_PATH"
          '';
      };

      borg-backup-mount-list = pkgs.writeShellApplication {
        name = "borg-backup-mount-list";
        runtimeInputs = [ pkgs.borgbackup ];
        text =
          # bash
          ''
            mount | grep borgfs
          '';
      };

      borg-backup-list = writeSudoApplication {
        name = "borg-backup-list";
        runtimeInputs = [ pkgs.borgbackup ];
        text = # bash
          ''
            TOOL_DESCRIPTION="List borg backups"
            ${shellScriptOptionHandling}
            ${shellScriptHelpers}

            parse_args "0" "$@"

            #shellcheck disable=SC2086
            borg list --remote-path $BORG_REMOTE_PATH $BORG_REMOTE
          '';
      };

      borg-backup-break-lock = writeSudoApplication {
        name = "borg-backup-break-lock";
        runtimeInputs = [ pkgs.borgbackup ];
        needsPassphrase = false;
        text =
          # bash
          ''
            TOOL_DESCRIPTION="Break a borg lock from a failed run"
            ${shellScriptOptionHandling}
            ${shellScriptHelpers}

            parse_args "0" "$@"

            #shellcheck disable=SC2086
            borg break-lock --remote-path $BORG_REMOTE_PATH $BORG_REMOTE
          '';
      };

      borg-backup-init = writeSudoApplication {
        name = "borg-backup-init";
        runtimeInputs = [ pkgs.borgbackup ];
        text =
          # bash
          ''
            TOOL_DESCRIPTION="Initialize a borg backup repository"
            ${shellScriptOptionHandling}
            ${shellScriptHelpers}

            parse_args "0" "$@"

            #shellcheck disable=SC2086
            borg init --remote-path $BORG_REMOTE_PATH --encryption=repokey "$BORG_REMOTE"
          '';
      };

      borg-backup-rename = writeSudoApplication {
        name = "borg-backup-rename";
        runtimeInputs = [ pkgs.borgbackup ];
        text =
          # bash
          ''
            TOOL_DESCRIPTION="Rename a borg backup"
            USAGE="<backup_name> <new_name>"
            ${shellScriptOptionHandling}
            ${shellScriptHelpers}

            parse_args "2" "$@"
            backup_name="''${POSITIONAL_ARGS[0]}"
            new_name="''${POSITIONAL_ARGS[1]}"

            #shellcheck disable=SC2086
            borg rename --remote-path $BORG_REMOTE_PATH -v "$BORG_REMOTE"::"$backup_name" "$new_name"
            echo "Renamed backup $backup_name with new_name $new_name"
          '';
      };

      borg-backup-delete = writeSudoApplication {
        name = "borg-backup-delete";
        runtimeInputs = [ pkgs.borgbackup ];
        text =
          # bash
          ''
            TOOL_DESCRIPTION="Delete a borg backup"
            USAGE="[--force] <backup_name>"
            EXTRA_HELP="  --force         Really delete (default is a dry run)"
            ${shellScriptOptionHandling}
            ${shellScriptHelpers}

            DRY_RUN="--dry-run"
            if [ "''${1-}" = "--force" ]; then
              DRY_RUN=""
              shift
            fi
            parse_args "1" "$@"
            backup_name="''${POSITIONAL_ARGS[0]}"

            #shellcheck disable=SC2086,SC2068
            borg delete $DRY_RUN --remote-path $BORG_REMOTE_PATH -v --list \
              "$BORG_REMOTE"::"$backup_name" \
              ''${POSITIONAL_ARGS[@]:1:''${#POSITIONAL_ARGS[@]}-1}
            if [ -n "$DRY_RUN" ]; then
              echo "Dry run, nothing deleted. Rerun with --force to delete $backup_name"
            else
              echo "Deleted backup $backup_name"
            fi
          '';
      };

      # See https://borgbackup.readthedocs.io/en/stable/usage/extract.html
      borg-backup-restore = writeSudoApplication {
        name = "borg-backup-restore";
        runtimeInputs = [ pkgs.borgbackup ];
        text =
          # bash
          ''
            TOOL_DESCRIPTION="Restore from a borg backup"
            USAGE="<backup_name> <restore_path>"
            ${shellScriptOptionHandling}
            ${shellScriptHelpers}

            parse_args "2" "$@"
            backup_name="''${POSITIONAL_ARGS[0]}"
            restore_path="''${POSITIONAL_ARGS[1]}"

            #shellcheck disable=SC2086,SC2068
            borg extract --remote-path $BORG_REMOTE_PATH -v \
              "$BORG_REMOTE"::"$backup_name" \
              --strip-components 1 -p "$restore_path" \
              --list \
              ''${POSITIONAL_ARGS[@]:2:''${#POSITIONAL_ARGS[@]}-1}

            echo "Restored backup $backup_name to $restore_path"
          '';
      };
      borg-backup-help = pkgs.writeShellApplication {
        name = "borg-backup-help";
        text = ''
          cat <<EOF
          ========================================================================
          BORG BACKUP TOOLS
          ========================================================================
          These are a custom set of tools for handling host-specific backups, but
          that are also catered to managing backups of other hosts in a way that
          doesn't require remembering/tweaking cli arguments.

          By default you will have a set of values declared by your Nix config, which
          handle your hosts backups on some primary backup server. These defaults
          will be used whenever running the scripts.

          However, you sometimes may need to admin or inspect other host's backups
          from a system that already has it's own defaults, in which case you can
          tweak environment variables to adjust behavior. These variables, as well
          as the backup tools, are described below.

          ========================================================================
          BORG BACKUP ENVIRONMENT SUMMARY
          ========================================================================
          These variables control how the borg-backup-* tools behave. You can
          override them in your shell to target different repos and run a
          group of commands specific to a "session". Most values shouldn't
          need to be modified, and not all variables are shown below. For
          source of truth, read the source.

          VARIABLE             DEFAULT VALUES ON THIS SYSTEM
          ------------------------------------------------------------------------
          BORG_SERVER          ${cfg.borgServer}
          BORG_HOST            ${config.networking.hostName}
          BORG_PORT            ${toString cfg.borgPort}
          BORG_USER            ${cfg.borgUser}

          BORG_REMOTE_REPO     ${cfg.borgBackupPath}/${config.networking.hostName}
          BORG_REMOTE_PATH     ${cfg.borgRemotePath}
          BORG_SSH_KEY         ${cfg.borgSshKey}
          BORG_SSH_AGENT       ${lib.optionalString (cfg.borgSshAgent != null) cfg.borgSshAgent}
          BORG_CACHE_DIR       ${cfg.borgCacheDir}
          BORG_LOG_PATH        ${cfg.borgBackupLogPath}
          BORG_MOUNT_PATH      ${cfg.borgMountDir}
          BORG_BACKUP_NAME     ${config.networking.hostName}-\$(date +%Y-%m-%d_%H-%M)
          BORG_BACKUP_PATHS    ${lib.concatStringsSep " " cfg.borgBackupPaths}

          BORG_BTRFS_VOLUME    ${cfg.borgBtrfsVolume}
          BORG_BTRFS_SUBVOLUME ${cfg.borgBtrfsSubvolume}
          BORG_PASSPHRASE      Read from /etc/borg/passphrase for this host, or
                               from sops for another host (needs a YubiKey)
          BORG_PASSPHRASE_HOST Host whose passphrase to use (default: BORG_HOST)
          ------------------------------------------------------------------------

          WHEN TO OVERRIDE:
          - Change BORG_HOST to list/restore backups from a different machine.
            Run the tools without sudo so the passphrase can come from sops.
          - Change BORG_PASSPHRASE_HOST if the repo uses another host's passphrase,
            like repos of external hosts, which use the one of the host backing
            them up.
          - Set BORG_TRACE=1 to see raw command execution (set -x).
          - Override BORG_SERVER/BORG_PORT if you are analyzing backups that aren't
            on the default server your system uses
          - BORG_REMOTE_PATH will differ if the server is NixOS, Synology, etc

          ========================================================================
          BORG BACKUP TOOLSET SUMMARY
          ========================================================================

          Most commands can be run without arguments, as they will use the
          default environment variables shown above.

          CORE COMMANDS
          - borg-backup-btrfs-subvolume: Backs up the @persist subvolume.
          - borg-backup-paths:           Runs the standard backup of configured paths.
                                         Not typically used if using persistence.
          - borg-backup-init:            Initializes a new repo on the remote server.
                                         Auto-run by borg-backup-btrfs-subvolume and borg-backup-paths
          - borg-backup-list:            Lists all archives in the remote repository.
          - borg-backup-help:            Shows borg-backup tool help output

          RESTORATION & INSPECTION
          - borg-backup-mount:           Mounts an archive to ${cfg.borgMountDir}.
          - borg-backup-umount:          Unmounts the backup directory.
          - borg-backup-restore:         Extracts an archive to a specific path.
          - borg-backup-mount-list:      Shows active FUSE/borgfs mounts.

          MAINTENANCE
          - borg-backup-rename:          Renames an existing archive.
          - borg-backup-delete:          Deletes a specific archive (dry run unless --force).
          - borg-backup-break-lock:      Clears a stale lock on the remote repository.
          - borg-backup-test-email:      Sends a test email via msmtp.

          DO YOU WANT TO KNOW MORE?
          - For tool usage examples run the command "tldr borg-backup"
          ========================================================================
          EOF
        '';
      };
      # FIXME: Add more explicit examples from atuin history
      borgTldrPage = ./borg-backup.page.md;

      borgTldrPackage =
        pkgs.runCommand "borg-backup-tldr-page-install" { }
          # bash
          ''
            mkdir -p $out/share/tldr/
            cp ${borgTldrPage} $out/share/tldr/borg-backup.page.md
          '';

    in
    lib.mkMerge [
      {
        environment.systemPackages = [
          pkgs.borgbackup
          borg-backup-init
          borg-backup-list
          borg-backup-mount
          borg-backup-mount-list
          borg-backup-umount
          borg-backup-rename
          borg-backup-paths
          borg-backup-test-email
          borg-backup-delete
          borg-backup-restore
          borg-backup-break-lock
          borg-backup-help
          borgTldrPackage
        ]
        ++ lib.optional hasImpermanence borg-backup-btrfs-subvolume;
        # This is needed to link the custom borg-backup tldr page above
        environment.pathsToLink = [ "/share/tldr" ];
        sops.secrets = lib.mkIf (cfg.borgSshAgent == null) {
          "keys/ssh/borg" = {
            owner = "root";
            group = "root";
            path = "${rootHome}/.ssh/id_borg";
          };
        };

        # Create the key in the TPM on hosts that have one. It's only used once
        # its .pub is in the repo, see useTpmKey above.
        ${namespace}.tpmSshKeys.keys.backup = lib.mkIf tpmCfg.enable { };

        # Other modules need access to files, so add overlay

        nixpkgs.overlays = [
          (final: prev: {
            inherit borg-backup-init borg-backup-paths borg-backup-list;
            borg-tldr-page = borgTldrPackage;
          })
        ];

      }
      {
        systemd =
          let
            backupTool = if hasImpermanence then borg-backup-btrfs-subvolume else borg-backup-paths;
            backupToolName = if hasImpermanence then "borg-backup-btrfs-subvolume" else "borg-backup-paths";
            serviceEntries = lib.optionalAttrs cfg.enableService {
              services."borg-backup" = {
                description = "Run ${backupToolName} to backup system";
                after = [ "network-online.target" ];
                wants = [ "network-online.target" ];
                restartIfChanged = false;
                serviceConfig = {
                  ExecStart =
                    pkgs.writeShellScript "borg-backup-inhibited"
                      # bash
                      ''
                        ${pkgs.systemd}/bin/systemd-inhibit \
                                            --why="Backing up data" \
                                            --who="${backupToolName}" \
                                            ${lib.getExe backupTool};
                      '';

                  # This is useful for debugging, but not ideal for systemd-inhibit
                  # Type = "forking";
                  # ExecStart =
                  #   pkgs.writeShellScript "borg-backup-forking"
                  #     # bash
                  #     ''
                  #       ${lib.getBin backupTool}/bin/${backupToolName} --debug &
                  #       echo $! > /run/borg-backup.pid
                  #     '';
                  # PIDFile = "/run/borg-backup.pid";
                  # RemainAfterExit = true;
                };
              };
              timers."borg-backup" = {
                description = "${backupToolName} backup service";
                wantedBy = [ "timers.target" ];
                requires = [ "network-online.target" ];
                after = [ "network-online.target" ];
                timerConfig = {
                  OnCalendar = "${cfg.borgBackupStartTime}";
                  Persistent = true;
                };
              };
            };
          in
          {
            tmpfiles.rules =
              let
                user = config.users.users.${config.hostSpec.primaryUsername}.name;
                group = config.users.users.${config.hostSpec.primaryUsername}.group;
              in
              # https://www.man7.org/linux/man-pages/man5/tmpfiles.d.5.html
              [
                # Without its own rule, a missing parent would be created as root
                "d ${homeDirectory}/mount 0755 ${user} ${group} -"
                "d ${homeDirectory}/mount/backup/ 0750 ${user} ${group} -"
              ];
          }
          // serviceEntries;
      }
    ]
  );
}
