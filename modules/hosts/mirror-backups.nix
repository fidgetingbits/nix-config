{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.services.mirror-backups;
  # Same key as borg backups (a TPM agent key or /root/.ssh/id_borg)
  inherit (config.${namespace}.services.backup) borgSshArgs;
  port = toString config.hostSpec.networking.ports.tcp.ssh;
  mirror-backups = pkgs.writeShellApplication rec {
    name = "mirror-backups";
    runtimeInputs = lib.attrValues {
      inherit (pkgs)
        msmtp
        coreutils
        rsync
        openssh
        util-linux
        ;
    };
    text =
      let
        recipients = lib.concatStringsSep ", " cfg.notify.to;
        leafFolders = lib.concatStringsSep " " cfg.folders.source.leafs;
        collectionFolders = lib.concatStringsSep " " cfg.folders.source.collections;
      in
      # bash
      ''
        function run_sync {
          subfolder=$1
          log=$2
          destination=${cfg.folders.destination}/"$subfolder"

          # --chmod ensures the files are group-accessible on host B, even if
          # they aren't normally on host A. This is needed because we use a
          # different user to copy the files from host A to B.
          #
          # known_hosts is a bind mounted file with impermanence, so ssh can't replace it.
          # Its error would land in the log and make a good run count as "result unknown".
          if ssh -l ${cfg.user} ${borgSshArgs} -p ${port} -oUpdateHostKeys=no ${cfg.server} \
            "mkdir -p \"$destination\" 2>/dev/null|| true" && \
            rsync -aHS \
              --stats \
              --delete \
              --chmod=Dg+srwx,Fg+rw,o-rwx \
              -e "ssh -l ${cfg.user} ${borgSshArgs} -p ${port} -oUpdateHostKeys=no" \
              ${cfg.folders.source.base}/"$subfolder/" \
              ${cfg.server}:"$destination" >> "$log" 2>&1; then

            # NOTE: This will break if rsync is used with -v for testing
            first=$(grep . "$log" | head -1)
            if echo "$first" | grep -q "Number of files"; then
              echo "succeeded!"
            elif echo "$first" | grep -q "@@@@"; then
              echo "failed due to being in luks unlock state"
            else
              echo "result unknown"
            fi
          else
              # If the ssh or rsync exit code was non-zero
              echo "failed with exit code $?"
          fi
        }

        function mail_results {
          result=$1
          log=$2
          msmtp -t <<EOF
        To: ${recipients}
        From: ${cfg.notify.from}
        Subject: [${config.networking.hostName}: mirror] Mirroring to ${cfg.server} $result

        $(cat "$log" || echo "ERROR: no logs")
        EOF
        }

        exec {LOCKFD}> /var/lock/${name}.lock
        if ! flock -n ''${LOCKFD}; then
          echo "Another backup running; exiting"
          exit 0
        fi

        # Temp logdir for accumulating per-sync log files
        logdir=$(mktemp -d)

        # Final log sent via email and preserved for follow up analysis
        mirror_log=/root/${name}-log.txt
        rm $mirror_log 2>/dev/null|| true

        declare -a folders
        folders=(${leafFolders})
        # Loop over each collections folder and sync each sub folder
        # shellcheck disable=SC2043
        for collection in ${collectionFolders}; do
          found=0
          while IFS= read -r -d "" folder
          do
            folders+=("$collection/$folder")
            found=1
          done < <(find "${cfg.folders.source.base}/$collection" -mindepth 1 -maxdepth 1 -type d -printf "%P\0")
          if [ "$found" = 0 ]; then
            echo "Nothing to mirror in ${cfg.folders.source.base}/$collection" | tee "$mirror_log" >&2
            mail_results "failed, $collection is missing or empty" "$mirror_log"
            exit 1
          fi
        done

        # Loop over each folder and copy it
        for folder in "''${folders[@]}"; do
          log=$(mktemp -p "$logdir")

          echo "Syncing ${cfg.folders.source.base}/$folder to ${cfg.server}:${cfg.folders.destination}/$folder"
          result=$(run_sync "$folder" "$log")

          {
            echo "${cfg.folders.source.base}/$folder to ${cfg.server}:${cfg.folders.destination}/$folder"
            echo "-----"
            cat "$log"
            echo "-----"
          } >> "$mirror_log"

          if [[ ! "$result" = "succeeded"* ]]; then
            # Exit on first failure encountered
            mail_results "$result" "$mirror_log"
            exit 1
          fi
        done

        mail_results "succeeded!" "$mirror_log"
      '';
  };
in
{
  options.${namespace}.services.mirror-backups = {
    enable = lib.mkEnableOption "Run a timer to mirror one systems backups to another";
    server = lib.mkOption {
      type = lib.types.str;
      description = "The server to mirror to";
    };
    package = lib.mkOption {
      type = lib.types.package;
      description = "Script package to use for the mirroring";
      default = mirror-backups;
    };
    user = lib.mkOption {
      type = lib.types.str;
      default = "borg";
      description = "The user to authenticate to the server with";
    };
    folders = {
      destination = lib.mkOption {
        type = lib.types.str;
        default = "/mnt/storage/mirror/";
        description = "The path on the destination server to mirror to";
      };
      source = {

        base = lib.mkOption {
          type = lib.types.str;
          default = "/mnt/storage/backup/";
          description = "The base path on the origin server to mirror files from";
        };
        leafs = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = ''
            List of folders to mirror entirely to the destination server.

            For example: /a/b/c will use rsync --delete /a/b/c to copy it to the
            destination and any additional contents in /a/b/c that were already on
            destination and are missing from source server will be deleted.

            This is suitable when /a/b/c is a folder ONLY used by the system
            mirroring this folder.

            If multiple servers share a parent folder that needs to have some
            contents backed up, use collectionFolders instead.
          '';
        };
        collections = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = ''
            List of folders whose containing folders should be copied to destination.

            For example: given folders /a/b/{c,d,e}, passing /a/b to collectionFolders will
            individually rsync --delete /a/b/c, /a/b/d, and /a/b/e folders. If the
            destination already had the /a/b folder and some other sub folders
            /a/b/foo, /a/b/bar, those folders will NOT be deleted.

            This is to be used when multiple servers use the same directory heirarchy, and you want to
            copy underlying folders without deleting missing folders from the parent.
            to delete any missing contents from this same folder on the destination. DO NOT
            use this to mirror a folder that other systems also mirror to the destination.

            This allows multiple backup servers to mirror their subfolders to a central folder without
            having to specify a unique parent folder, which simplifies backup access for users
            recovering from the mirror.
          '';

        };
      };
    };
    time = lib.mkOption {
      type = lib.types.str;
      default = "*-*-* 4:00:00";
      description = "systemd OnCalender time to trigger the mirroring.";
    };
    notify = lib.mkOption {
      type = lib.types.submodule {
        options = {
          to = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ config.hostSpec.email.admin ];
            example = [ "admin@example.com" ];
            description = "List of emails to send notifications to";
          };
          from = lib.mkOption {
            type = lib.types.str;
            default = config.hostSpec.email.notifier;
            example = "notifications@example.com";
            description = "Email address to send notifications from";
          };
        };

      };
      default = { };
    };
  };
  config = lib.mkIf cfg.enable {
    systemd = {
      services."mirror-backups" = {
        description = "Mirror local backups to the remote system";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        serviceConfig = {
          ExecStart = # bash
            ''
              ${pkgs.systemd}/bin/systemd-inhibit \
                --why='Mirror local backups' \
                --who='Mirror Script' \
                --mode=block \
                ${lib.getExe cfg.package}'';
          RemainAfterExit = false;
        };
      };
      timers."mirror-backups" = {
        description = "Mirror local backups to the remote system";
        wantedBy = [ "timers.target" ];
        after = [ "network-online.target" ];
        requires = [ "network-online.target" ];
        timerConfig = {
          OnCalendar = cfg.time;
          Persistent = true;
          RandomizedDelaySec = "1h";
        };
      };
    };

    # Uses the backup module's key, see borgSshArgs above
    assertions = [
      {
        assertion = config.${namespace}.services.backup.enable;
        message = "mirror-backups uses the backup module's SSH key, so services.backup must be enabled";
      }
    ];
  };
}
