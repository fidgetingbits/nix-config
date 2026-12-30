# This config's defaults for the wireguard module, kept out of the module so it
# stays free of ooze/o-lan details:
#
# - Any client defaults to connecting to ooze over vpn.<domain>, routing only
#   the VPN subnet. A host only needs `enable = true; role = "client";`.
# - Any locally managed system that is also roaming automatically gets set up
#   as a client, also routing the home LAN and resolving the domain over the VPN.
{
  config,
  lib,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.wireguard;
  net = config.hostSpec.networking;
  subnet = net.subnets.o-lan;
  inherit (subnet) wg-subnet;
  inherit (config.hostSpec)
    isLocal
    isRoaming
    hostName
    domain
    ;
in
{
  config = lib.mkMerge [
    (lib.mkIf (cfg.enable && cfg.role == "client") {
      ${namespace}.wireguard = {
        peers = lib.mkDefault [ subnet.hosts.ooze ];
        allowedIPs = lib.mkDefault [ wg-subnet.cidr ];
        endpoint = lib.mkDefault "vpn.${domain}";
        wireguardPort = lib.mkDefault net.ports.udp.wireguard;
        rosenpassPort = lib.mkDefault net.ports.udp.rosenpass;
        subnet = lib.mkDefault wg-subnet;
        dns = {
          # Both run services.wireguard-dns. oedo is the fallback, reached through
          # ooze's tunnel, so allowedIPs needs to include its LAN address
          servers = lib.mkDefault [
            wg-subnet.hosts.ooze.ip
            subnet.hosts.oedo.ip
          ];
          domain = lib.mkDefault domain;
        };
      };
    })
    (lib.mkIf (isLocal && isRoaming && (subnet.hosts.${hostName}.wireguardPubKey != "")) {
      ${namespace}.wireguard = {
        enable = true;
        role = "client";
        allowedIPs = [
          wg-subnet.cidr
          subnet.cidr
        ];
        dns.enable = true;
      };
    })
  ];
}
