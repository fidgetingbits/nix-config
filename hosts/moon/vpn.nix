# IMPORTANT: For roaming o-lan systems, this is automatic
# via modules/hosts/auto/wireguard.nix
{
  config,
  namespace,
  lib,
  inputs,
  ...
}:
let
  net = config.hostSpec.networking;
  subnet = net.subnets.o-lan;
  inherit (subnet) wg-subnet;
  inherit (config.hostSpec)
    domain
    ;

  secretsFolder = lib.toString inputs.nix-secrets;
  sopsFolder = secretsFolder + "/sops/";
  hostName = config.networking.hostName;
  wg-if = config.${namespace}.wireguard.interface;
in
{
  ${namespace}.wireguard = {
    enable = true;
    role = "client";
    allowedIPs = [
      wg-subnet.cidr
    ];

    # For backups, see services.backup
    directPeers = [
      {
        host = wg-subnet.hosts.moth;
        endpoint = "moth.${domain}";
      }
    ];

    subnet = wg-subnet;
    dns = {
      enable = true;
      server = wg-subnet.dns;
      inherit domain;
    };
  };

  networking.wireguard.interfaces.${wg-if}.ips = lib.mkForce [
    "${wg-subnet.hosts.moon.ip}/32"
  ];

  networking.hosts = {
    "${wg-subnet.hosts.ooze.ip}" = [ "photos.${domain}" ];
  };

  # FIXME: This should just already be part of using the wireguard module no?
  # Also an issue on ooze, onyx
  sops.secrets = {
    "keys/wireguard/wgsk" = {
      sopsFile = "${sopsFolder}/${hostName}.yaml";
    };
  };
}
