{
  config,
  lib,
  namespace,
  ...
}:
let
  servicePort = config.hostSpec.networking.ports.tcp.commafeed;
in
{
  options.${namespace}.services.commafeed.enable = lib.mkEnableOption "the commafeed RSS reader";

  config = lib.mkIf config.${namespace}.services.commafeed.enable {
    services.commafeed = {
      enable = true;
    };

    ${namespace}.services.nginxProxy.services = [
      {
        subDomain = "rss";
        extraDomains = [ "rss.${config.hostSpec.domain}" ];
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
            directory = "/var/lib/private/commafeed";
            user = "nobody";
            group = "nogroup";
            mode = "u=rwx,g=r-x,o=";
            # mode = "0700";
          }
        ];
      };
    };
  };
}
