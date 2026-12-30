# Where apps put downloads, pictures, etc. Without this, apps pick their own
# folders (eg: firefox creates ~/Downloads every time it starts)
# Auto-imported by ./default.nix
{
  config,
  osConfig,
  lib,
  ...
}:
let
  home = config.home.homeDirectory;
in
lib.mkIf osConfig.hostSpec.useWindowManager {
  xdg.userDirs = {
    enable = true;
    setSessionVariables = false;

    desktop = "${home}/.desktop";
    documents = "${home}/documents";
    download = "${home}/downloads";
    music = "${home}/media/music";
    pictures = "${home}/images";
    projects = null;
    publicShare = "/var/empty";
    templates = "${home}/tmp";
    videos = "${home}/media/video";
  };

  # GNOME writes its own copies on first login, which would block activation
  xdg.configFile = {
    "user-dirs.dirs".force = true;
    "user-dirs.conf".force = true;
  };
}
