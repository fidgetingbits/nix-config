{
  pkgs,
  lib,
  namespace,
  ...
}:
{
  ${namespace} = {
    desktop.enable = true;
    ghostty.enable = true;
    media.enable = true; # Spotify
    chat.enable = true; # Signal
    niri.startupCommands = [ ];
  };

  home.packages = lib.attrValues {
    inherit (pkgs)
      libreoffice
      ;
  };

  # Drop the voxtype and yubikey plugins, and their bar widgets
  programs.noctalia.settings = {
    plugins = {
      enabled = lib.mkForce [ ];
      source = lib.mkForce [ ];
    };
    bar.widgets.end = lib.mkForce [
      "tray"
      "notifications"
      "clipboard"
      "bluetooth"
      "volume"
      "brightness"
      "battery"
      "network"
    ];
  };

  home.sessionVariables = {
    # This variable prevents the following from being spammed to the console constantly:
    # "MESA: warning: Support for this platform is experimental with Xe KMD, bug reports may be ignored."
    # See https://docs.mesa3d.org/envvars.html for details
    MESA_LOG_FILE = "/dev/null";
  };

  stylix.cursor = lib.mkForce {
    name = lib.mkForce "catppuccin-mocha-light-cursors";
    package = lib.mkForce pkgs.catppuccin-cursors.mochaLight;
    size = lib.mkForce 40;
  };
}
