{
  config,
  namespace,
  lib,
  ...
}:
let
  atuinPort = config.hostSpec.networking.ports.tcp.atuin;
in
{
  options.${namespace}.services.atuin.enable = lib.mkEnableOption "the atuin sync server";

  config = lib.mkIf config.${namespace}.services.atuin.enable {
    # atuin listens on 127.0.0.1 (the module default) and clients sync through
    # https://atuin.<host>.<domain>, so no firewall port is opened for it.
    ${namespace} = {
      services.nginx.enable = true;
      services.nginxProxy.services = [
        {
          subDomain = "atuin";
          port = atuinPort;
          ssl = false;
        }
      ];
    };
    services.atuin = {
      enable = true;
      port = atuinPort;
      # Enable temporarily to register a new account
      openRegistration = false;
      maxHistoryLength = 1000000; # 1 million entries to start
    };
  };
}
