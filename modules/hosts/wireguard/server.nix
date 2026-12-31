{
  inputs,
  config,
  lib,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.wireguard;
  inherit (lib.custom.network) mkWireguardPeer;
  pskEntry = name: "keys/wireguard/psk/${name}";
in
lib.mkIf (cfg.enable && cfg.role == "server") {
  boot.kernel.sysctl = {
    "net.ipv4.ip_forward" = 1;
    "net.ipv6.conf.all.forwarding" = 1;
  };
  networking = {
    nat = {
      enable = true;
      enableIPv6 = false;
      internalInterfaces = [ cfg.interface ];
      inherit (cfg) externalInterface;
    };

    firewall = {
      allowedUDPPorts = [
        cfg.wireguardPort
        cfg.rosenpassPort
      ];
    };

    wireguard = {
      interfaces = {
        ${cfg.interface} = {
          peers = map (
            host:
            mkWireguardPeer host
            // lib.optionalAttrs (lib.elem host.name cfg.presharedKeyPeers) {
              presharedKeyFile = config.sops.secrets.${pskEntry host.name}.path;
            }
          ) cfg.peers;
        };
      };
    };
  };

  sops.secrets = lib.genAttrs (map pskEntry cfg.presharedKeyPeers) (_: {
    sopsFile = "${lib.toString inputs.nix-secrets}/sops/${config.networking.hostName}.yaml";
    # The key is only read when the interface starts
    restartUnits = [ "wireguard-${cfg.interface}.service" ];
  });

  # See ./default.nix for base settings
  services.rosenpass.settings.listen = [ "0.0.0.0:${toString cfg.rosenpassPort}" ];

  assertions = [
    {
      assertion = cfg.allowedIPs == null;
      message = "The allowedIPs option shouldn't be set for the server, as it is automatically configured using peers";
    }
    {
      assertion = cfg.endpoint == null;
      message = "The endpoint option shouldn't be set for a server.";
    }
    {
      # Rosenpass sets the pre-shared key of its peers itself
      assertion = lib.all (
        name: lib.elem name cfg.rosenpassExempt && lib.any (host: host.name == name) cfg.peers
      ) cfg.presharedKeyPeers;
      message = "Every host in wireguard.presharedKeyPeers has to be in wireguard.peers and wireguard.rosenpassExempt.";
    }
  ];
}
