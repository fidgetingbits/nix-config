# An unattended box with a raid array at another site (moth, myth)
{
  config,
  lib,
  namespace,
  ...
}:
{
  options.${namespace}.roles.storage-server.enable = lib.mkEnableOption "the storage server role";

  config = lib.mkIf config.${namespace}.roles.storage-server.enable {
    services = {
      dyndns.enable = lib.mkDefault true;
      # Override the physical key to reboot on short press
      logind.settings.Login.HandlePowerKey = lib.mkForce "reboot";
      btrfs.autoScrub = {
        enable = lib.mkDefault true;
        interval = lib.mkDefault "monthly"; # The raids use nvmes
      };
      remoteLuksUnlock = {
        enable = lib.mkDefault true;
        notify.to = lib.mkDefault config.hostSpec.email.${config.hostSpec.hostName}.alerts;
        ssh.users = [
          "aa"
          "ta"
        ];
      };
    };

    ${namespace} = {
      tpmSshKeys.enable = lib.mkDefault true;
      resolved.enable = lib.mkDefault true;
      logind.enable = lib.mkDefault true;
      # Admin access goes through ooze
      wireguard = {
        enable = lib.mkDefault true;
        role = lib.mkDefault "client";
      };
      services.monit = {
        enable = lib.mkDefault true;
        usage.fileSystem = {
          enable = lib.mkDefault true;
          # FIXME:This should be automated from disko subvolume parsing or something
          fileSystems = {
            rootfs.path = "/";
            storage.path = "/mnt/storage";
          };
        };
        health = {
          disks = {
            enable = lib.mkDefault true;
            smart.disks = map (d: lib.baseNameOf d) config.introdus.disks.raidDisks;
            emmc.enable = lib.mkDefault true;
          };
          mdadm = {
            enable = lib.mkDefault true;
            disks = [ "md127" ];
          };
          btrfs = {
            enable = lib.mkDefault true;
            inherit (config.services.btrfs.autoScrub) fileSystems;
          };
        };
      };
    };
  };
}
