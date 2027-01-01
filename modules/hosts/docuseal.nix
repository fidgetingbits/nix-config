# FIXME: This needs to assert nginx is enabled if using proxy
{
  inputs,
  config,
  lib,
  namespace,
  ...
}:
let
  inherit (lib) mkIf mkOption types;
  servicePort = config.hostSpec.networking.ports.tcp.docuseal;
  cfg = config.services.docuseal;
  sopsFolder = (lib.toString inputs.nix-secrets) + "/sops";
in
{
  options.services.docuseal = {
    useProxy = mkOption {
      type = types.bool;
      default = true;
      description = "Expose service through nginx reverse proxy, with acme certs";
    };
  };
  config = lib.mkIf cfg.enable {
    sops.secrets = {
      "keys/docuseal" = {
        sopsFile = "${sopsFolder}/${config.hostSpec.hostName}.yaml";
      };
    };
    # FIXME: Should send a PR to docuseal to fix LoadCredential
    systemd.services.docuseal.serviceConfig.LoadCredential = "docusealSecret:${
      config.sops.secrets."keys/docuseal".path
    }";
    services.docuseal = {
      # NOTE: Trying to use /%d crashed ruby. Normally you'd %d/... but
      # docuseal option wants a full path, so tried anyway
      #secretKeyBaseFile = "/%d/docusealSecret";
      secretKeyBaseFile = "/run/credentials/docuseal.service/docusealSecret";
    };
    ${namespace} = {
      services.nginxProxy.services = mkIf cfg.useProxy [
        {
          subDomain = "docuseal";
          port = servicePort;
          ssl = false;
        }
      ];
      # nixpkgs sets a relative path, which systemd skips
      systemdChecks.ignore."docuseal.service" = [ "EnvironmentFile" ];
    };

    environment = lib.optionalAttrs config.introdus.impermanence.enable {
      persistence = {
        "${config.hostSpec.persistFolder}".directories = [
          {
            directory = "/var/lib/private/docuseal";
            user = "nobody";
            group = "nogroup";
          }
          {
            directory = "/var/log/private/docuseal";
            user = "nobody";
            group = "nogroup";
          }
        ];
      };
    };
  };
}
