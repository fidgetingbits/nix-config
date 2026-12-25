# NOTE: All .nix files in ./ are auto-loaded, so look there for extra logic
{
  lib,
  config,
  namespace,
  ...
}:
let
  net = config.hostSpec.networking;
  grove = net.subnets.grove;
  inherit (net.subnets.o-lan) wg-subnet;
in
{
  imports = lib.flatten [
    (lib.custom.scanPaths ./.) # Load all extra host-specific *.nix files
  ];

  services.dyndns.enable = true;

  services.remoteLuksUnlock = {
    enable = true;
    notify.to = config.hostSpec.email.${config.hostSpec.hostName}.alerts;
    ssh.users = [
      "aa"
      "ta"
    ];
  };

  # Override the physical key to reboot on short press
  services.logind.settings.Login.HandlePowerKey = lib.mkForce "reboot";

  # Setup NUT server and corresponding client for USB-attached UPS device
  services.ups = {
    server.enable = true;
    username = "nut";
    name = "cyberpower";
    powerDownTimeOut = 2 * 60; # 2m. UPS reports ~10min
  };
  power.ups.ups.cyberpower = {
    driver = "usbhid-ups";
    description = "CyberPower CP1500PFCLCDa";
    port = "auto";
    directives = [
      "vendorid = 0764"
      "productid = 0601"
    ];
  };
  # Try to avoid bluez package
  hardware.bluetooth.enable = lib.mkForce false;

  services.btrfs.autoScrub = {
    enable = true;
    interval = "monthly"; # Because of this raid uses nvme's
    # Defaults to all filesystems
    # fileSystems = [
    #   "/"
    #   "/mnt/storage"
    # ];
  };

  ${namespace} = {
    tpmSshKeys.enable = true;
    resolved.enable = true;
    logind.enable = true;
    # Admin access goes through ooze. myth is a direct peer, so traffic between the two
    # doesn't. myth connects to us, so the wireguard and rosenpass UDP ports need to be
    # forwarded to moth.
    wireguard = {
      enable = true;
      role = "client";
      directPeers = [ { host = wg-subnet.hosts.myth; } ];
    };
    services.monit = {
      enable = true;
      usage = {
        fileSystem = {
          enable = true;
          # FIXME:This should be automated from disko subvolume parsing or something
          fileSystems = {
            rootfs = {
              path = "/";
            };
            storage = {
              path = "/mnt/storage";
            };
          };
        };
      };
      health = {
        disks = {
          enable = true;
          smart.disks = map (d: lib.baseNameOf d) config.introdus.disks.raidDisks;
          emmc = {
            enable = true;
            disks = {
              "mmc-SCA64G_0x56567305" = { };
            };
          };
        };
        mdadm = {
          enable = true;
          disks = [ "md127" ];
        };
        btrfs = {
          enable = true;
          inherit (config.services.btrfs.autoScrub) fileSystems;
        };
      };
    };

    services.forgejo = {
      enable = true;
      mailer = false;
      theme = false;
      adminUser = "fidgetingbits";
      adminEmail = "forgejo-admin@${config.hostSpec.domain}";
      #rootURL = "git.${config.hostSpec.hostName}.${config.hostSpec.domain}";
    };
    services.nginxProxy = {
      defaultAllowList = [
        grove.cidr # FIXME:
      ];
      defaultDenyList = [ "all" ];
    };
  };

  # Temporary add auditd to monitor folder disappearance
  # FIXME:This is copied from elsewhere, so review after. Just want something
  # so ausearch actually works
  security.auditd.enable = true;
  environment.etc = {
    "audit/audit.conf".text = ''
      local_events = yes
      write_logs = yes
      log_file = /var/log/audit/audit.log
      log_group = wheel
      log_format = ENRICHED
      flush = INCREMENTAL_ASYNC
      freq = 50
      max_log_file = 8
      num_logs = 5
      priority_boost = 4
      name_format = NONE
      max_log_file_action = ROTATE
      space_left = 75
      space_left_action = SYSLOG
      verify_email = yes
      action_mail_acct = root
      admin_space_left = 50
      admin_space_left_action = SUSPEND
      disk_full_action = SUSPEND
      disk_error_action = SUSPEND
      use_libwrap = yes
      tcp_listen_queue = 5
      tcp_max_per_addr = 1
      tcp_client_max_idle = 0
      distribute_network = no
    '';
  };

}
