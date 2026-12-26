# Follows hostSpec.isDevelopment but never sets it, since that also decides which secrets a host gets
{
  config,
  osConfig,
  lib,
  namespace,
  ...
}:
{
  options.${namespace}.roles.development.enable = lib.mkEnableOption "the development role" // {
    default =
      osConfig.${namespace}.roles.development.enable
      && config.home.username == osConfig.hostSpec.primaryUsername;
  };

  config = lib.mkIf config.${namespace}.roles.development.enable {
    ${namespace}.reversing.enable = lib.mkDefault true;
  };
}
