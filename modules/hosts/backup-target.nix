# Receiving side of borg backups and backup mirroring (moth, myth).
#
# Client keys run through a forced command that only allows `borg serve` (by
# default only for the client's own repo, see clients.*.borg), or rrsync under
# mirrorPath. Clients that log in as another user (a person's own machines
# backing up into borgPath/<user>) only get `borg serve` under their own
# folder. Optionally takes read-only btrfs snapshots of the storage subvolume
# with btrbk.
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
      # args: <key name> <allow mirror 0|1> <borg: none|repo|path> [paths...]
      key="''${1:-unknown}"
      allow_mirror="''${2:-0}"
      borg_mode="''${3:-none}"
      shift 3 || true
      case "$cmd" in
        *"borg serve"*)
          restrict=()
          case "$borg_mode" in
            repo) for p in "$@"; do restrict+=(--restrict-to-repository "$p"); done ;;
            path) for p in "$@"; do restrict+=(--restrict-to-path "$p"); done ;;
            *) deny "$key" ;;
          esac
          [ "''${#restrict[@]}" -gt 0 ] || deny "$key"
          exec borg serve ${lib.optionalString cfg.appendOnly "--append-only "}"''${restrict[@]}"
          ;;
        # mirror-backups sends "rsync --server ...", mirror-oath-backups sends
        # "/run/current-system/sw/bin/rsync --server ..."
        *"rsync --server"*)
          [ "$allow_mirror" = 1 ] || deny "$key"
          SSH_ORIGINAL_COMMAND="rsync --server''${cmd#*rsync --server}"
          export SSH_ORIGINAL_COMMAND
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
      borg =
        if !isBorgUser client then
          [
            "path"
            "${cfg.borgPath}/${client.user}"
          ]
        else if client.borg == "all" then
          [
            "path"
            cfg.borgPath
          ]
        else if client.borg == "repo" then
          [ "repo" ] ++ client.repos
        else
          [ "none" ];
      args = lib.escapeShellArgs (
        [
          client.name
          (if isBorgUser client then "1" else "0")
        ]
        ++ borg
      );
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
      description = "Only `borg serve` may open repos. Keys with borg = \"all\" get all of it.";
    };
    repoDir = lib.mkOption {
      type = types.str;
      default = cfg.borgPath;
      defaultText = lib.literalExpression "borgPath";
      description = "Folder holding one borg repo per client host, named after the host";
    };
    mirrorPath = lib.mkOption {
      type = types.str;
      default = "/mnt/storage/mirror";
      description = "Only path mirror-backups may rsync into";
    };
    appendOnly = lib.mkOption {
      type = types.bool;
      default = false;
      description = "Run `borg serve --append-only`";
    };
    clients = lib.mkOption {
      type = types.listOf (
        types.submodule (
          { config, ... }:
          {
            options = {
              name = lib.mkOption {
                type = types.str;
                description = "Name logged when this key is denied";
              };
              key = lib.mkOption {
                type = types.str;
                description = "SSH public key, without options";
              };
              host = lib.mkOption {
                type = types.str;
                default = config.name;
                defaultText = lib.literalExpression "name";
                description = "Host the key belongs to, used for its default repo";
              };
              borg = lib.mkOption {
                type = types.enum [
                  "repo"
                  "all"
                  "none"
                ];
                default = "repo";
                description = ''
                  What `borg serve` may open for keys of the backup user: only
                  `repos`, everything under borgPath, or nothing (mirror-only keys).
                '';
              };
              repos = lib.mkOption {
                type = types.listOf types.str;
                default = [ "${cfg.repoDir}/${config.host}" ];
                defaultText = lib.literalExpression ''[ "''${repoDir}/''${host}" ]'';
                description = "Borg repos this key may open when borg is \"repo\"";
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
        )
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
        systemd.services.btrbk-backup-target = {
          unitConfig.RequiresMountsFor = [ "/mnt/btr-storage" ];
          serviceConfig.ExecStartPre = "+${pkgs.coreutils}/bin/install -d -m 0750 -o root -g btrbk /mnt/btr-storage/@snapshots";
        };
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
