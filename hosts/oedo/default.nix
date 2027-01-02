# NOTE: Beelink GR9 BIOS dedicates 96gb to gpu and don't have the option to
# go low and expose everything via GTT like on framework, so just leave it
# dedicated.
#
# See BIOS setting: Advanced -> AMD CBS -> NBIO Common Options -> GFX Configuration
{
  lib,
  config,
  pkgs,
  namespace,
  ...
}:
{
  imports = lib.flatten [
    (lib.custom.scanPaths ./.) # Load all extra host-specific *.nix files
  ];

  ${namespace} = {
    secureBoot.enable = true;
    luksAbsentKey.enable = true;
    tpmSopsKey.enable = true;
    roles.workstation.enable = true;
    gns3.enable = true;
    services.syncthing.enable = true;
    # libvirt.enable = true;
    # binaryninja.enable = true;
    # cynthion.enable = true;
    printing.enable = true;
    saleae.enable = true;
    remote-builder.enable = true;
    services.backup = {
      enable = true;
      borgBackupStartTime = "*-*-* 22:00:00";
    };
    services.heartbeat-check = {
      enable = true;
      interval = 10 * 60;
      hosts = [ "ooze" ];
    };
    # Fallback for ooze
    services.wireguard-dns.enable = true;
    services.llama-swap = {
      enable = true;
      allowedHosts = [
        "ossa"
        "onyx"
        # ATM roaming systems will appear as ooze when routing via wireguard
        "ooze"
        "opia"
      ];
      # See models set in modules/hosts/llm/llama-swap.nix for full list
      # Keep default ("all") for now, since everything should run on this box
      # FIXME: We should probably trim stuff that is "weak" and only for Strix Point
      # models = [
      #
      # ];
    };
    networking.granularFirewall.allowedRules.llama-swap.hosts =
      let
        inherit (config.hostSpec.networking) subnets;
      in
      [
        { ip = subnets.n-lan.cidr; }
        { ip = subnets.p-lan.cidr; }
      ];
    modules.hardware.radeon.enable = true;
    services.immichML =
      let
        hosts = config.hostSpec.networking.subnets.o-lan.hosts;
      in
      {

        # FIXME: Temporary so I can update the rest of the system
        enable = false;
        isRemoteMachineLearningServer = true; # Host ML parsing server only allowed
        immichServers = [ hosts.ooze ]; # List of systems allowed to access ML service
      };
  };

  # Bootloader.
  boot.supportedFilesystems = [ "ntfs" ];

  services.remoteLuksUnlock.sealWithTpm = true;

  introdus = {
    system.initrd-wifi = {
      enable = true;
      interface = "wlp193s0";
      drivers = [
        "mt7925e"
      ];
      # A string, so that the file is part of the system closure. The bootloader
      # installer copies it into the initrd
      configFile = "${lib.custom.relativeToRoot "secrets/wpa_supplicant-olan.conf"}";
    };
  };

  services.gnome.gnome-keyring.enable = true;

  networking.networkmanager.enable = true;
  networking.networkmanager.wifi.powersave = false;
  # FIXME:double check this
  networking.dhcpcd.wait = "background";

  # ooze checks for all other hosts, so we just check ooze
  # Redundancy in case ooze goes down
  services.dyndns = {
    enable = true;
    subDomains = [ "ogre" ];
  };
  environment.systemPackages = [
    pkgs.unstable.lshw
    pkgs.introdus.nixos-extract-initrd
  ];

  # 6.19.6 won't boot, so revert for now
  boot.kernelPackages = lib.mkForce pkgs.linuxPackages_6_18;

  # FIXME: This could all be automated in a module with hostSpec isWifi and
  # isRoaming and isRemote
  wifi = {
    enable = true;
    wlans = [ "o-lan" ];
  };

  boot.kernelParams =
    let
      # 96 GiB dedicated in BIOS
      sz = toString ((96 * 1024 * 1024 * 1024) / 4096);
    in
    [
      "amd_iommu=off" # disables VFIO for local llm speed
      "amdttm.pages_limit=${sz}"
      "amdttm.page_pool_size=${sz}"
      "ttm.pages_limit=${sz}"
      "ttm.page_pool_size=${sz}"
    ];

  services.btrfs.autoScrub = {
    enable = true;
    interval = "monthly";
  };

  # ${namespace}.services.monit = {
  #   enable = true;
  #   usage = {
  #     fileSystem = {
  #       enable = true;
  #       # FIXME:This should be automated from disko subvolume parsing or something
  #       fileSystems = {
  #         rootfs = {
  #           path = "/";
  #         };
  #       };
  #     };
  #   };
  #   health = {
  #     disks = {
  #       enable = true;
  #       smart.disks = map (d: lib.baseNameOf d) [ config.introdus.disks.primary ];
  #     };
  #     btrfs = {
  #       enable = true;
  #       inherit (config.services.btrfs.autoScrub) fileSystems;
  #     };
  #   };
  # };

}
