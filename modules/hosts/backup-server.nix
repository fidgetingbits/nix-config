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
    environment.systemPackages = [ pkgs.borgbackup ];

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
      backup-target = {
        enable = true;
        # Peers back up into <storage>/backup/<owner>/<host>, see backup below
        repoDir = "${storage}/backup/${cfg.owner}";
        clients = lib.concatMap backupKeyClients cfg.users;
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
