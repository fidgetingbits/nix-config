{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
{
  config = lib.mkIf config.${namespace}.gnome.enable {
    home.packages = [ pkgs.gnomeExtensions.kimpanel ];
    dconf.settings = {
      "org/gnome/shell" = {
        enabled-extensions = [ "kimpanel@kde.org" ];
      };
    };
  };
}
