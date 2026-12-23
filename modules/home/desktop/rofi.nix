{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
{
  config = lib.mkIf config.${namespace}.desktop.enable {
    home.packages = [
      pkgs.introdus.rofi-copyq
    ];
    programs.rofi = {
      enable = true;
    };
  };
}
