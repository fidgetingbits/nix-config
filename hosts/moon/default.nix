# Beelink EQR5
{
  inputs,
  lib,
  config,
  namespace,
  ...
}:
let
  inherit (config.hostSpec) domain hostName persistFolder;
in
{
  imports = lib.flatten [
    inputs.adblock-hosts.nixosModule
    (lib.custom.scanPaths ./.) # Load all extra host-specific *.nix files
  ];

  ${namespace} = {
    gnome.enable = true;
    resolved.enable = true;
    fonts.enable = true;
    logind.enable = true;
    # Created here rather than by services.backup, which stays off until the key is fetched
    tpmSshKeys = {
      enable = true;
      keys.backup = { };
    };
    services = {
      # moon only gets a TPM key and no sops one, so there's nothing to back up with until its
      # public key is in nix-secrets. moth picks it up from there, see docs/tpm-ssh-keys.md.
      backup = {
        enable = lib.custom.tpmPublicKey hostName "backup" != null;
        borgBackupStartTime = "*-*-* 04:30:00";
        borgServer = "moth.${domain}";
        borgRemotePath = "/run/current-system/sw/bin/borg";
        borgBackupPath = "/mnt/storage/backup/aa";
        borgNotifyTo = config.hostSpec.email.${hostName}.backups;
        # Not encrypted, so it isn't the default /dev/mapper device
        borgBtrfsVolume = config.fileSystems.${persistFolder}.device;
      };
      blocky.enable = true;
      unifi.enable = true;
      xrdp.enable = true;
    };
  };

  # Turn off nginx reverse proxy
  services.unifi.useProxy = lib.mkForce false;
  services.dyndns.enable = true;

  wifi = {
    enable = true;
    wlans = [ "moon" ];
  };

  networking.networkmanager.enable = true;
  networking.networkmanager.wifi.powersave = false;
  services.gnome.gnome-keyring.enable = true;

  # Auto-login as regular user
  services.displayManager.autoLogin = {
    user = lib.mkForce "ca";
  };
  services.displayManager.sddm.autoLogin = {
    relogin = true;
  };

  services.logind = {
    settings.Login.HandlePowerKey = lib.mkForce "reboot";
  };

  sops = {
    secrets = {
      "keys/ssh/ed25519" = {
        # User/group created by the autosshTunnel module
        owner = "autossh";
        group = "autossh";
        path = "/etc/ssh/id_ed25519";
      };
      "keys/ssh/ed25519_pub" = {
        owner = "autossh";
        group = "autossh";
        path = "/etc/ssh/id_ed25519.pub";
      };
    };
  };

  tunnels.cakes.enable = true;

  services.keyd = {
    enable = true;
    keyboards.default = {
      ids = [ "*" ]; # Apply to all keyboards
      settings = {
        main = {
          mute = "noop";
          volumedown = "noop";
          volumeup = "noop";
        };
      };
    };
  };

  # Add ad-blocking to hosts file
  networking.stevenBlackHosts.enable = true;
}
