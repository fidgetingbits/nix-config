{
  config,
  lib,
  namespace,
  ...
}:
{
  options.${namespace}.podman.enable = lib.mkEnableOption "podman with docker compatibility";

  config = lib.mkIf config.${namespace}.podman.enable {
    virtualisation = {

      podman = {
        enable = true;
        # Required for containers under podman-compose to be able to talk to each other.
        defaultNetwork.settings.dns_enabled = true;
        # Needed to use things like https://github.com/nektos/act to test github workflows
        dockerSocket.enable = true;
        # Create a `docker` alias for podman, to use it as a drop-in replacement
        dockerCompat = true;
      };
    };

    environment = lib.optionalAttrs config.introdus.impermanence.enable {
      persistence = {
        "${config.hostSpec.persistFolder}".directories = [ "/var/lib/containers" ];
      };
    };
  };
}
