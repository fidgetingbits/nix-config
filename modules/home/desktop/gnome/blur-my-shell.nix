{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
{
  config = lib.mkIf config.${namespace}.gnome.enable {
    home.packages = [ pkgs.gnomeExtensions.blur-my-shell ];
    dconf.settings = {
      "org/gnome/shell" = {
        enabled-extensions = [ "blur-my-shell@aunetx" ];
      };
    };
  };
}
