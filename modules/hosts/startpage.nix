# A locally hosted startpage for the browser.
{
  pkgs,
  namespace,
  config,
  lib,
  ...
}:
let
  dawn = pkgs.fetchFromGitHub {
    owner = "b-coimbra";
    repo = "dawn";
    rev = "34c917c6c55833fa2e90988a92317bcb0983425d";
    hash = "sha256-FrU9bFBmJnSoyrkYxeJxxfMVjDiyCRo4giQeIqZEYWE=";
  };
in
{
  options.${namespace}.startpage.enable = lib.mkEnableOption "the local browser start page";

  config = lib.mkIf config.${namespace}.startpage.enable {
    ${namespace} = {
      services.nginx.enable = true;
      networking.granularFirewall.enable = true;
    };

    # With no explicit rules this will make nginx listen on localhost only
    # No SSL certs will make it listen on localhost:80, which is okay.
    # WARNING: On a system hosting actual nginxProxy services, this may be
    # problematic. Current untested.
    services.nginx = {
      virtualHosts.localhost = {
        locations."/" = {
          root = dawn;
          extraConfig = ''
            default_type text/html;
          '';
        };
      };
    };
  };
}
