{
  config,
  lib,
  namespace,
  ...
}:
{
  options.${namespace}.services.nginxProxy = {
    defaultAllowList = lib.mkOption {
      type = lib.types.nullOr (lib.types.listOf lib.types.str);
      default = null;
      example = [ "all" ];
      description = "List of allowed hosts for all virtualhosts";
    };

    defaultDenyList = lib.mkOption {
      type = lib.types.nullOr (lib.types.listOf lib.types.str);
      default = null;
      example = [ "all" ];
      description = "List of denied hosts for all virtualhosts";
    };

    extraAllowLists = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.str);
      default = { };
      example = {
        rss = [ "10.0.0.5" ];
      };
      description = ''
        Hosts that may use a single service, on top of defaultAllowList. Keyed
        by the service's subDomain, and also covers its extraDomains.
      '';
    };
    services = lib.mkOption {
      type = lib.types.listOf (
        lib.types.submodule {
          options = {
            subDomain = lib.mkOption {
              type = lib.types.str;
              description = ''
                Sub-domain name for the proxy. By default uses: ''${subDomain}.''${hostname}.''${domain}.
                For additional domains, use cfg.extraDomains
              '';
            };
            extraDomains = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
              example = [ "foo.example.com" ];
              description = ''
                List of additional subdomains that are mapped in addition to the normal ''${subDomain}.''${hostname}.''${domain}.
                This allows you to say have git.example.com, in addition to the default git.serverName.example.com
              '';
            };
            port = lib.mkOption {
              type = lib.types.port;
              description = "Local port to proxy to";
            };
            ssl = lib.mkOption {
              type = lib.types.bool;
              default = true;
              description = "Use SSL";
            };
            extraHostSettings = lib.mkOption {
              type = lib.types.attrsOf lib.types.anything;
              default = { };
              description = "Extra nginx virtualhost settings and configuration";
            };
            extraLocationSettings = lib.mkOption {
              type = lib.types.attrsOf lib.types.anything;
              default = { };
              description = "Extra nginx location settings and configuration";
            };
          };
        }
      );
      default = [ ];
      description = ''
        List of services to proxy using nginx.virtualhosts, each service has an
        ACME certificate generated for the subdomain.
      '';
    };
  };

  config =
    let
      cfg = config.${namespace}.services.nginxProxy;
      subDomains = map (service: service.subDomain) cfg.services;
      isAcmeDomain = domain: lib.hasSuffix ".${config.hostSpec.domain}" domain;
    in
    {
      assertions = [
        {
          assertion = lib.all (name: lib.elem name subDomains) (lib.attrNames cfg.extraAllowLists);
          message = "nginxProxy.extraAllowLists names a subDomain that no service here uses. Known: ${lib.concatStringsSep ", " subDomains}";
        }
        {
          assertion = cfg.extraAllowLists == { } || cfg.defaultDenyList != null;
          message = "nginxProxy.extraAllowLists has no effect without a defaultDenyList.";
        }
      ];

      services.nginx.virtualHosts = lib.mkMerge (
        lib.concatMap (
          service:
          let
            domains = [
              "${service.subDomain}.${config.hostSpec.hostName}.${config.hostSpec.domain}"
            ]
            ++ service.extraDomains;
            allowList =
              lib.optionals (cfg.defaultAllowList != null) cfg.defaultAllowList
              ++ cfg.extraAllowLists.${service.subDomain} or [ ];
            uri = if service.ssl then "https" else "http";
          in
          map (domain: {
            "${domain}" = {
              listenAddresses = [ "0.0.0.0" ];
              onlySSL = true;
              useACMEHost = if isAcmeDomain domain then domain else null;
              locations."/" = lib.mkMerge [
                {
                  recommendedProxySettings = true;
                  proxyPass = "${uri}://127.0.0.1:${toString service.port}";
                  # Add optional white/black listing
                  extraConfig = lib.mkAfter (
                    lib.optionalString (cfg.defaultAllowList != null || cfg.defaultDenyList != null) ''
                      ${lib.concatStringsSep "\n" (map (host: "allow ${host};") allowList)}
                      ${
                        if cfg.defaultDenyList != null then
                          lib.concatStringsSep "\n" (map (host: "deny ${host};") cfg.defaultDenyList)
                        else
                          ""
                      }
                    ''
                  );
                }
                service.extraLocationSettings
              ];
            }
            // service.extraHostSettings;
          }) domains
        ) cfg.services
      );

      security.acme.certs = lib.mkMerge (
        lib.concatMap (
          service:
          let
            domains = [
              "${service.subDomain}.${config.hostSpec.hostName}.${config.hostSpec.domain}"
            ]
            # Filter out anything that doesn't end with the primary domain, since host may use
            # some redirect tricks for other public domains we don't want to generate certs for.
            # FIXME: Make the set of domains to generate certs for configurable, in case a host
            # has multiples
            ++ (lib.filter isAcmeDomain service.extraDomains);
          in
          map (domain: {
            "${domain}" = {
              inherit domain;
              group = config.services.nginx.group;
            };
          }) domains
        ) cfg.services
      );
    };
}
