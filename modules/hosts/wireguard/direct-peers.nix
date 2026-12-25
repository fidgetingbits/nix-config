# Links between two clients that skip the server. Without this, client to client
# traffic goes client -> server -> client and uses the server's bandwidth twice.
#
# The peer's /32 is more specific than the VPN subnet that is routed to the server,
# so WireGuard picks the direct peer for it without any extra routes.
{
  config,
  lib,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.wireguard;
  inherit (lib.custom.network) mkWireguardPeer;

  mkDirectPeer =
    { host, endpoint }:
    mkWireguardPeer host
    // (
      if endpoint == null then
        {
          # There is no name to look up again
          dynamicEndpointRefreshSeconds = 0;
        }
      else
        {
          endpoint = "${endpoint}:${toString cfg.wireguardPort}";
          # Keeps the NAT open, so the other side can reach us too
          persistentKeepalive = 25;
        }
    );

  acceptsConnections = lib.any (peer: peer.endpoint == null) cfg.directPeers;
in
lib.mkIf (cfg.enable && cfg.directPeers != [ ]) {
  networking.wireguard.interfaces.${cfg.interface}.peers = map mkDirectPeer cfg.directPeers;

  networking.firewall.allowedUDPPorts = lib.mkIf acceptsConnections [
    cfg.wireguardPort
    cfg.rosenpassPort
  ];
  services.rosenpass.settings.listen = lib.mkIf acceptsConnections [
    "0.0.0.0:${toString cfg.rosenpassPort}"
  ];

  assertions = [
    {
      assertion = cfg.role == "client";
      message = "wireguard.directPeers is only for clients. The server already lists every client in wireguard.peers.";
    }
  ];
}
