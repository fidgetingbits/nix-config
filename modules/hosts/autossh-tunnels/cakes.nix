{
  config,
  lib,
  namespace,
  ...
}:
let
  cfg = config.tunnels.cakes;
  tpmKey = config.${namespace}.tpmSshKeys.keys.tunnel;
  # Use the TPM-held key once its public half is in nix-secrets (`just
  # tpm-pubkeys <host>`). Authorize it on the server first.
  useTpmKey = lib.custom.tpmPublicKey config.networking.hostName "tunnel" != null;
in
{
  options = {
    tunnels.cakes = {
      enable = lib.mkEnableOption "cakes tunnel";
      sopsEntry = lib.mkOption rec {
        type = lib.types.str;
        default = "keys/ssh/ed25519";
        example = default;
        description = "Yaml path in sops file that points to the ssh key";
      };

      keyPath = lib.mkOption rec {
        type = lib.types.str;
        default = "/etc/ssh/id_ed25519";
        example = default;
        description = "Passwordless host key for tunnel creation via ssh";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    ${namespace}.tpmSshKeys = {
      enable = true;
      keys.tunnel = {
        user = "autossh";
        group = "autossh";
      };
    };
    systemd.services.autossh-freshcakes = lib.mkIf useTpmKey {
      wants = [ "ssh-tpm-agent-tunnel.service" ];
      after = [ "ssh-tpm-agent-tunnel.service" ];
    };

    sops = lib.mkIf (!useTpmKey) {
      secrets = {
        "${cfg.sopsEntry}" = {
          owner = "autossh";
          group = "autossh";
          path = cfg.keyPath;
        };
        "${cfg.sopsEntry}_pub" = {
          owner = "autossh";
          group = "autossh";
          path = "${cfg.keyPath}.pub";
        };
      };
    };
    services.autosshTunnels.sessions = {
      freshcakes = {
        user = "tunnel";
        host = config.hostSpec.networking.hosts.freshcakes;
        port = 22;
        secretKey = if useTpmKey then tpmKey.publicKey else cfg.keyPath;
        identityAgent = if useTpmKey then tpmKey.socket else null;
        tunnels = [
          {
            localPort = config.hostSpec.networking.ports.tcp.jellyfin;
            remotePort = config.hostSpec.networking.ports.tcp.jellyfin;
          }
        ];
      };
    };
  };
}
