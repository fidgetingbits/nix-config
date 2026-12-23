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
    lib.mkEnableOption "the graphical desktop (also turns on niri and gnome by default)";

  config = lib.mkIf config.${namespace}.desktop.enable {
    # NOTE: thunar comes from host level atm
    home.packages = lib.attrValues {
      inherit (pkgs)
        wl-clipboard
        # tools used in config
        brightnessctl
        playerctl
        wireplumber
        ;
    };
  };
}
