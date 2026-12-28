{
  pkgs,
  lib,
  namespace,
  ...
}:
{
  ${namespace} = {
    mouseCursor = "catppuccin";
    roles.simple-desktop.enable = true;
    chat.enable = true; # Signal
    fcitx5.enable = true; # Chewing, toggled with Alt+Space
    # Shown until noctalia draws the wallpaper. Same sky as the boot screen
    umbriel.settings.colors.backdrop = "#3c8096";
  };

  home.packages = lib.attrValues {
    inherit (pkgs)
      libreoffice
      ;
  };

  home.sessionVariables = {
    # This variable prevents the following from being spammed to the console constantly:
    # "MESA: warning: Support for this platform is experimental with Xe KMD, bug reports may be ignored."
    # See https://docs.mesa3d.org/envvars.html for details
    MESA_LOG_FILE = "/dev/null";
  };
}
