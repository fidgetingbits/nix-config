# Beelink EQR5
# NOTE: All .nix files in ./ are auto-loaded, so look there for extra logic
{
  lib,
  config,
  namespace,
  ...
}:
let
  inherit (config.hostSpec) domain networking;
  inherit (networking.subnets.o-lan) wg-subnet;
in
{
  imports = lib.flatten [
    (lib.custom.scanPaths ./.) # Load all extra host-specific *.nix files
  ];

  # wlo1 boot delay
  #
  # FIXME: I removed wlo1 entirely from facter.json since the below didn't work,
  # but leaving it in. See facter.json.wlo1.bk for old version (or regenerate).
  #
  # Add neededForBoot = false to stop the 1m30s wait on startup once
  # https://github.com/NixOS/nixpkgs/pull/360092 is finalized
  #
  # None of these work to stop the 1m30s delay on boot, but leaving for reference
  # boot.blacklistedKernelModules = [
  #   "iwlwifi"
  # ];
  # networking.interfaces.wlo1.useDHCP = false;
  # systemd.network.netdevs.wlo1.enable = false;

  # Connect our NUT client to the UPS on the network
  services.ups = {
    client.enable = true;
    name = "ups";
    username = "monuser";
    ip = config.hostSpec.networking.subnets.${config.hostSpec.hostName}.hosts.synology.ip;
    powerDownTimeOut = 60 * 30; # 30m. UPS reports ~45min
  };

  ${namespace} = {
    roles.storage-server.enable = true;
    # moth is a direct peer, so traffic between the two doesn't go through ooze. We connect
    # to moth, so nothing needs to be forwarded to myth.
    wireguard.directPeers = [
      {
        host = wg-subnet.hosts.moth;
        endpoint = "moth.${domain}";
      }
    ];
    services.monit.health.disks.emmc.disks."mmc-DV4064_0x6101b932" = { };
  };
}
