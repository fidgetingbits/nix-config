{
  config,
  lib,
  namespace,
  ...
}:
let
  servicePort = config.hostSpec.networking.ports.tcp.paperless;

  domain = config.hostSpec.domain;
  hostnames = [
    "paperless.${domain}"
    "paperless.${config.networking.hostName}.${domain}"
  ];
  hostnamesWithSchema = map (host: "https://${host}") hostnames;
in
{
  options.${namespace}.services.paperless.enable = lib.mkEnableOption "paperless document management";

  config = lib.mkIf config.${namespace}.services.paperless.enable {
    # FIXME: set up declarative admin user like https://github.com/pschmitt/nixos-config/blob/08b45c88b26487a9d622393defc51fce3c6e81cd/services/paperless-ngx.nix#L105

    services.paperless = {
      enable = true;
      database.createLocally = false; # Uses SQLite in dataDir, not the postgres on ooze
      port = servicePort;

      # https://docs.paperless-ngx.com/configuration/
      settings = {
        # Prevent django CSRF errors on setup
        PAPERLESS_CSRF_TRUSTED_ORIGINS = lib.concatStringsSep "," hostnamesWithSchema;
      };
    };

    ${namespace}.services.nginxProxy.services = [
      {
        subDomain = "paperless";
        port = servicePort;
        ssl = false;
        extraLocationSettings = {
          proxyWebsockets = true;
        };
      }
    ];

    environment = lib.optionalAttrs config.introdus.impermanence.enable {
      persistence = {
        "${config.hostSpec.persistFolder}".directories = [
          {
            directory = config.services.paperless.dataDir; # Database and documents
            inherit (config.services.paperless) user group;
            mode = "u=rwx,g=r-x,o=";
          }
        ];
      };
    };
  };
}
