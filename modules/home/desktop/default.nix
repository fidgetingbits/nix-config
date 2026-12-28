{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
{
  imports = lib.custom.scanPaths ./.;

  options.${namespace}.desktop.enable =
    lib.mkEnableOption "the graphical desktop (also turns on niri, and gnome on hosts that have it, by default)";

  config = lib.mkIf config.${namespace}.desktop.enable {
    home.packages = lib.attrValues {
      inherit (pkgs)
        wl-clipboard
        chromium # for sites that don't work in firefox
        # tools used in config
        brightnessctl
        playerctl
        wireplumber
        ;
    };
  };
}
