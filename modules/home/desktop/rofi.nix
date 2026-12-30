{
  config,
  lib,
  namespace,
  ...
}:
{
  config = lib.mkIf config.${namespace}.desktop.enable {
    programs.rofi = {
      enable = true;
    };
  };
}
