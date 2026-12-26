# Follows hostSpec.isDevelopment but never sets it, since that also decides which secrets a host gets
{
  config,
  lib,
  namespace,
  ...
}:
{
  options.${namespace}.roles.development.enable = lib.mkEnableOption "the development role" // {
    default = config.hostSpec.isDevelopment;
    defaultText = lib.literalExpression "config.hostSpec.isDevelopment";
  };

  config = lib.mkIf config.${namespace}.roles.development.enable {
    ${namespace} = {
      podman.enable = lib.mkDefault true;
      wireshark.enable = lib.mkDefault true;
    };
  };
}
