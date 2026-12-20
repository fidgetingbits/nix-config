{ inputs, ... }:
{
  hostSpec = {
    hostName = "onyx";
    primaryUsername = "aa";
    isWork = false;
    voiceCoding = false;
    useYubikey = true;
    useWayland = true;
    useWindowManager = true;
    isAutoStyled = true;
    useNeovimTerminal = true;
    hdr = true;
    scaling = "2";
    isProduction = true;
    useAtticCache = true;
    isDevelopment = true;
    isRoaming = true;
    isAdmin = true;
    users = [
      "aa"
    ];
    wallpaper = "${inputs.nix-assets}/images/wallpapers/astronaut.webp";
    defaultDesktop = "niri-uwsm";
    persistFolder = "";
  };
}
