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
    niri = {
      startupCommands = [ ];
      # Shown until noctalia draws the wallpaper. Same night sky as the boot screen
      backdropColor = "#0b1230";
    };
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

  # introdus sets firefox up for dark pages
  programs.firefox = {
    profiles.default.settings."ui.systemUsesDarkTheme" = lib.mkForce 0;
    policies.ExtensionSettings."addon@darkreader.org".installation_mode = "blocked";
  };

  home.sessionVariables = {
    # This variable prevents the following from being spammed to the console constantly:
    # "MESA: warning: Support for this platform is experimental with Xe KMD, bug reports may be ignored."
    # See https://docs.mesa3d.org/envvars.html for details
    MESA_LOG_FILE = "/dev/null";
  };

  stylix.cursor = lib.mkForce {
    name = lib.mkForce "catppuccin-latte-dark-cursors";
    package = lib.mkForce pkgs.catppuccin-cursors.latteDark;
    size = lib.mkForce 40;
  };
}
