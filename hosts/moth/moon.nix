# moon connects to us directly over WireGuard, only to back itself up here. Like myth, it
# uses the forwarded wireguard and rosenpass UDP ports. Its repo is in backup/aa, so it
# gets mirrored to myth too.
{
  config,
  lib,
  namespace,
  ...
}:
let
  inherit (config.hostSpec.networking) ports;
  inherit (config.hostSpec.networking.subnets.o-lan.wg-subnet.hosts) moon;
  moonTpmKey = lib.custom.tpmPublicKey "moon" "backup";
in
{
  ${namespace} = {
    wireguard.directPeers = [ { host = moon; } ];

    # Null until it's fetched, see docs/tpm-ssh-keys.md
    services.backup-target.clients = lib.optional (moonTpmKey != null) {
      name = "moon";
      key = moonTpmKey;
    };
  };

  # moon can only reach ssh, like it's limited on ooze
  networking.nftables.ruleset =
    let
      iif = config.${namespace}.wireguard.interface;
    in
    ''
      table inet moon_backup {
        chain input {
          type filter hook input priority -10; policy accept;
          iifname "${iif}" ip saddr ${moon.ip} ct state vmap { established : accept, related : accept };
          iifname "${iif}" ip saddr ${moon.ip} tcp dport ${toString ports.tcp.ssh} accept;
          iifname "${iif}" ip saddr ${moon.ip} icmp type echo-request accept;
          iifname "${iif}" ip saddr ${moon.ip} log prefix "WG MOON DROP" drop;
        }
        chain forward {
          type filter hook forward priority -10; policy accept;
          iifname "${iif}" ip saddr ${moon.ip} log prefix "WG MOON DROP" drop;
        }
      }
    '';
}
