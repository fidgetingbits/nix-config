# Receiving side of borg backups and backup mirroring (moth, myth).
#
# Client keys run through a forced command that only allows `borg serve`
# under borgPath, rrsync under mirrorPath, and the `mkdir -p` the mirror
# scripts run first. Clients that log in as another user (a person's own
# machines backing up into borgPath/<user>) only get `borg serve` under
# their own folder. Optionally takes read-only btrfs snapshots of the
# storage subvolume with btrbk.
{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.services.backup-target;
  inherit (lib) types;

  gate = pkgs.writeShellApplication {
    name = "backup-target-gate";
    runtimeInputs = [
      pkgs.borgbackup
      pkgs.rrsync
      pkgs.coreutils
      pkgs.util-linux
    ];
    text = ''
      cmd="''${SSH_ORIGINAL_COMMAND:-}"
      deny() {
        logger -t backup-target-gate "denied for ''${1}: $cmd"
        echo "backup-target-gate: command not allowed" >&2
        exit 1
      }
      key="''${1:-unknown}"
      borg_path="''${2:?}"
      allow_mirror="''${3:-0}"

      case "$cmd" in
        *"borg serve"*)
          exec borg serve ${lib.optionalString cfg.appendOnly "--append-only "}--restrict-to-path "$borg_path"
          ;;
        # mirror-backups sends "rsync --server ...", mirror-oath-backups sends
        # "/run/current-system/sw/bin/rsync --server ..."
        *"rsync --server"*)
          [ "$allow_mirror" = 1 ] || deny "$key"
          # -absolute: mirror-backups sends absolute paths under mirrorPath
          # -wo: clients may only write
          exec rrsync -wo -absolute ${lib.escapeShellArg cfg.mirrorPath}
          ;;
        "mkdir -p "*)
          [ "$allow_mirror" = 1 ] || deny "$key"
          dir="''${cmd#mkdir -p }"
          # Both mirror scripts append "2>/dev/null || true"
          dir="''${dir%% 2>/dev/null*}"
          dir="''${dir%%2>/dev/null*}"
          dir="''${dir//\"/}"
          case "$dir" in
            *[[:space:]\;\|\&\$\`\<\>]*) deny "$key" ;;
          esac
          real="$(realpath -m -- "$dir")"
          case "$real/" in
            ${lib.escapeShellArg cfg.mirrorPath}/*) exec mkdir -p -- "$real" ;;
            *) deny "$key" ;;
          esac
          ;;
        *)
          deny "$key"
          ;;
      esac
    '';
  };

  isBorgUser = client: client.user == cfg.user;
  mkKey =
    client:
    let
      borgPath = if isBorgUser client then cfg.borgPath else "${cfg.borgPath}/${client.user}";
      args = lib.escapeShellArgs [
        client.name
        borgPath
        (if isBorgUser client then "1" else "0")
      ];
    in
    ''restrict,command="${lib.getExe gate} ${args}" ${lib.trim client.key}'';
in
{
  options.${namespace}.services.backup-target = {
    enable = lib.mkEnableOption "confined SSH access and snapshots for a borg and mirror target";
    user = lib.mkOption {
      type = types.str;
      default = "borg";
      description = "User that backup clients log in as";
    };
    borgPath = lib.mkOption {
      type = types.str;
      default = "/mnt/storage/backup";
      description = "Only path `borg serve` may open repos under";
    };
    mirrorPath = lib.mkOption {
      type = types.str;
      default = "/mnt/storage/mirror";
      description = "Only path mirror-backups may rsync into";
    };
    appendOnly = lib.mkOption {
      type = types.bool;
      default = false;
      description = ''
        Run `borg serve --append-only`. Client-side `borg prune` then no longer
        frees space, so pruning and `borg compact` have to run on this host.
      '';
    };
    clients = lib.mkOption {
      type = types.listOf (
        types.submodule {
          options = {
            name = lib.mkOption {
              type = types.str;
              description = "Name logged when this key is denied";
            };
            key = lib.mkOption {
              type = types.str;
              description = "SSH public key, without options";
            };
            user = lib.mkOption {
              type = types.str;
              default = cfg.user;
              defaultText = lib.literalExpression "config.${namespace}.services.backup-target.user";
              description = ''
                User the key logs in as. Keys for any user other than the backup
                user may only run `borg serve` under borgPath/<user>.
              '';
            };
          };
        }
      );
      default = [ ];
      description = "Keys allowed to back up or mirror into this host";
    };
    snapshots = {
      enable = lib.mkOption {
        type = types.bool;
        default = true;
        description = "Take read-only btrfs snapshots of the storage subvolume";
      };
      device = lib.mkOption {
        type = types.str;
        default = "/dev/mapper/encrypted-storage";
        description = "Block device holding the storage btrfs filesystem";
      };
      subvolume = lib.mkOption {
        type = types.str;
        default = "@storage";
        description = "Subvolume to snapshot";
      };
      onCalendar = lib.mkOption {
        type = types.str;
        default = "daily";
        description = "When to take snapshots. Run after the nightly backups and mirrors.";
      };
      retention = lib.mkOption {
        type = types.str;
        default = "14d 4w";
        description = "btrbk snapshot_preserve value";
      };
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        users.users = lib.mapAttrs (_: clients: {
          openssh.authorizedKeys.keys = map mkKey clients;
        }) (lib.groupBy (c: c.user) cfg.clients);
      }
      (lib.mkIf cfg.snapshots.enable {
        # The top-level subvolume, so @snapshots sits next to @storage
        fileSystems."/mnt/btr-storage" = {
          device = cfg.snapshots.device;
          fsType = "btrfs";
          options = [
            "subvolid=5"
            "noatime"
            "nofail"
          ];
        };
        systemd.tmpfiles.rules = [ "d /mnt/btr-storage/@snapshots 0750 root btrbk -" ];
        services.btrbk.instances.backup-target = {
          inherit (cfg.snapshots) onCalendar;
          settings = {
            snapshot_preserve_min = "2d";
            snapshot_preserve = cfg.snapshots.retention;
            volume."/mnt/btr-storage" = {
              snapshot_dir = "@snapshots";
              subvolume.${cfg.snapshots.subvolume} = { };
            };
          };
        };
      })
    ]
  );
}
