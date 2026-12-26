# A host that travels
{
  config,
  lib,
  namespace,
  ...
}:
{
  options.${namespace}.roles.laptop.enable = lib.mkEnableOption "the laptop role" // {
    default = config.hostSpec.isRoaming;
    defaultText = lib.literalExpression "config.hostSpec.isRoaming";
  };

  config = lib.mkIf config.${namespace}.roles.laptop.enable {
    ${namespace}.logind.enable = lib.mkDefault true;
    # FIXME: Does this need to be name spaced?
    wifi = {
      enable = lib.mkDefault true;
      roaming = lib.mkDefault true;
    };
    # Just set the console font, don't mess with the font settings
    console.earlySetup = lib.mkDefault true;
    # Bluetooth
    services.blueman.enable = lib.mkDefault true;
  };
}
