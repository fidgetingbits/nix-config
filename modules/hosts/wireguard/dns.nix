# DNS server for VPN clients. Answers <host>.wg.<domain> from wg-subnet.hosts
# and forwards every other query to the LAN resolver, so clients get the same
# answers for <domain> as they would on the LAN.
#
# This is separate from the wireguard module's enable/role, because the fallback
# server (oedo) isn't a VPN server. Every host running this serves identical
# data, so clients can use them in any order.
{
  config,
  lib,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.services.wireguard-dns;
  olan = config.hostSpec.networking.subnets.o-lan;
  inherit (olan) wg-subnet;
  inherit (config.hostSpec) hostName;
  isVpnServer =
    config.${namespace}.wireguard.enable && config.${namespace}.wireguard.role == "server";
in
{
  options.${namespace}.services.wireguard-dns = {
    enable = lib.mkEnableOption "DNS server for WireGuard clients";

    zone = lib.mkOption {
      type = lib.types.str;
      default = "wg.${config.hostSpec.domain}";
      defaultText = lib.literalExpression ''"wg.''${config.hostSpec.domain}"'';
      description = "Zone holding the VPN addresses. Unknown names in it get NXDOMAIN and are never forwarded.";
    };

    listenAddresses = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ olan.hosts.${hostName}.ip ] ++ lib.optional isVpnServer wg-subnet.hosts.${hostName}.ip;
      defaultText = lib.literalMD "the host's o-lan address, plus its VPN address on the VPN server";
      description = "Addresses to serve DNS on.";
    };

    upstreams = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ olan.gateway ];
      defaultText = lib.literalMD "the o-lan gateway";
      description = "Resolvers for everything outside the zone.";
    };

    allowedSubnets = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        olan.cidr
        wg-subnet.cidr
      ];
      defaultText = lib.literalMD "o-lan and the VPN subnet";
      description = "Source subnets allowed to query the server.";
    };
  };

  config = lib.mkIf cfg.enable {
    services.dnsmasq = {
      enable = true;
      # Don't change how the host itself resolves names
      resolveLocalQueries = false;
      settings = {
        # Only bind the listed addresses, whenever they show up. This avoids
        # clashing with systemd-resolved and podman, and means it doesn't matter
        # if wg0 comes up later or restarts.
        bind-dynamic = true;
        listen-address = cfg.listenAddresses;

        no-resolv = true;
        server = cfg.upstreams;
        # /etc/hosts maps <hostName>.<domain> to 127.0.0.1, which must not be
        # handed out to clients
        no-hosts = true;

        local = [ "/${cfg.zone}/" ];
        # Also creates the matching PTR records
        host-record = lib.mapAttrsToList (name: host: "${name}.${cfg.zone},${host.ip}") wg-subnet.hosts;
        local-ttl = 60;
        cache-size = 1000;
      };
    };

    networking.firewall.extraInputRules = ''
      ip saddr { ${lib.concatStringsSep ", " cfg.allowedSubnets} } meta l4proto { tcp, udp } th dport 53 accept comment "Allow wireguard-dns"
    '';
  };
}
