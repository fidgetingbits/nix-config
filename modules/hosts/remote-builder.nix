# Accepts nix builds from other hosts as the unprivileged `builder` user.
#
# Clients log in with their TPM builder key and sign what they build locally
# (see distributed-builds); builders only accept inputs signed by a client's
# key. A client without both keys in nix-secrets is left out.
#
# Outputs a builder sends back are unsigned unless the builder signs them, and
# a client may pass them on to another builder as inputs. So each builder with
# a signing key (just nix-signing-key <builder>) signs what it builds, and
# builders trust each other's keys.
# NOTE: Adding a new client key here requires rebuilding the build machines.
{
  config,
  lib,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.remote-builder;
  builderName = "builder";
  ready =
    host: lib.custom.tpmPublicKey host "builder" != null && lib.custom.nixSigningKey host != null;
  clients = lib.filter ready cfg.clients;
  hostName = config.networking.hostName;
  signs = lib.custom.nixSigningKey hostName != null;
  peerKeys = lib.filter (k: k != null) (map lib.custom.nixSigningKey (lib.remove hostName cfg.peers));
in
{
  options.${namespace}.remote-builder = {
    enable = lib.mkEnableOption "accepting nix builds from other hosts";
    clients = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "ossa" ];
      description = "Hosts that offload builds here";
    };
    peers = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "oedo"
        "oppo"
        "ooze"
      ];
      description = "Build hosts whose signed outputs are accepted here";
    };
  };

  config = lib.mkIf cfg.enable {
    users.users.${builderName} = {
      isSystemUser = true; # Forces < 1000 UID, which is ignored by sddm
      uid = 800; # Try to force it below 1000 since isSystemUser isn't working
      useDefaultShell = true;
      group = builderName;
      description = "Remote Nix Build User";
      openssh.authorizedKeys.keys = map (host: lib.custom.tpmPublicKey host "builder") clients;
    };

    users.groups.${builderName} = { };
    nix.settings = {
      extra-trusted-public-keys = map lib.custom.nixSigningKey clients ++ peerKeys;
      # allowed-users is limited to @users, which builder isn't in
      allowed-users = [ builderName ];
    }
    // lib.optionalAttrs signs {
      secret-key-files = [ config.sops.secrets."keys/nix-signing".path ];
    };

    sops.secrets = lib.optionalAttrs signs {
      "keys/nix-signing" = {
        owner = "root";
        mode = "0400";
      };
    };
  };
}
