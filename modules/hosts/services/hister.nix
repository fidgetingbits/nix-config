{
  lib,
  pkgs,
  config,
  namespace,
  ...
}:
let
  ports = config.hostSpec.networking.ports;
in
{
  options.${namespace}.services.hister.enable = lib.mkEnableOption "hister local document search";

  config = lib.mkIf config.${namespace}.services.hister.enable {
    services.hister = {
      enable = true;
      package = pkgs.unstable.hister; # FIXME: Need > 0.17 to fix https://github.com/asciimoo/hister/issues/739. Maybe after 26.11 switch back
      port = ports.tcp.hister;
      dataDir = "/var/lib/hister";

      settings = {
        app = {
          title = "Hister";
          subtitle = "Stay awhile and search";
        };
        server = {
          base_url = "https://hister.${config.networking.hostName}.${config.hostSpec.domain}";
        };
        semantic_search = {
          enable = true;
          embedding_endpoint = "http://ooze.${config.hostSpec.domain}:${toString ports.tcp.llama-swap}/v1/embeddings";
          embedding_model = "nomic-embed-text";
          dimensions = 768;
          max_context_length = 512;
          query_prefix = "search_query: ";
          document_prefix = "search_document: ";
        };
      };
    };

    environment = lib.optionalAttrs config.introdus.impermanence.enable {
      persistence."${config.hostSpec.persistFolder}" = {
        directories = [
          {
            directory = config.services.hister.dataDir;
            user = "hister";
            group = "hister";
          }
        ];
      };
    };

    ${namespace}.services.nginxProxy.services = [
      {
        subDomain = "hister"; # Creates hister.host.domain
        # extraDomains = [ "search.${config.hostSpec.domain}" ];
        port = ports.tcp.hister;
        ssl = false;

        extraLocationSettings = {
          # Needed for search to work
          proxyWebsockets = true;
        };
      }
    ];
  };
}
