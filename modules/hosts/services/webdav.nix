# webdav server for graphene (seedvault) backups
{
  config,
  lib,
  namespace,
  ...
}:
let
  servicePort = config.hostSpec.networking.ports.tcp.webdav;
in
{
  options.${namespace}.services.webdav.enable =
    lib.mkEnableOption "a WebDAV server for phone backups";

  config = lib.mkIf config.${namespace}.services.webdav.enable {
    sops.secrets."passwords/webdav" = {
      owner = "webdav";
      group = "webdav";
    };

    services.webdav-server-rs = {
      enable = true;
      # debug = true;
      settings = {
        server.listen = [
          "0.0.0.0:${toString servicePort}"
        ];
        accounts = {
          auth-type = "htpasswd.default";
          acct-type = "unix";
        };
        # `nix shell nixpkgs#apacheHttpd`
        # `htpasswd -B -c ./htpasswd <username>`
        htpasswd.default = {
          htpasswd = config.sops.secrets."passwords/webdav".path;
        };
        location = [
          {
            route = [ "/*path" ];
            directory = "/var/lib/webdav";
            handler = "filesystem";
            methods = [ "webdav-rw" ];
            autoindex = true;
            auth = "true";
          }
        ];
      };
    };

    ${namespace}.services.nginxProxy.services = [
      {
        subDomain = "webdav";
        port = servicePort;
        ssl = false;
        # Some grapheneos app backups fail without larger body
        extraLocationSettings = {
          extraConfig = ''
            client_max_body_size 10G;
          '';
        };
      }
    ];

    environment = lib.optionalAttrs config.introdus.impermanence.enable {
      persistence = {
        "${config.hostSpec.persistFolder}".directories = [
          {
            directory = "/var/lib/webdav";
            user = "webdav";
            group = "webdav";
            mode = "u=rwx,g=rwx,o=";
          }
        ];
      };
    };
  };
}
