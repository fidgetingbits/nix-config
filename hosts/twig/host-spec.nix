{ inputs, ... }:
{
  hostSpec = {
    hostName = "twig";
    primaryUsername = "aa";

    # System type flags
    isWork = true;
    isDevelopment = true;
    isRoaming = true;
    isAdmin = true;
    isAutoStyled = true;
    isProduction = true;

    isAMDGpu = true;
    useRocm = true;
    rocmTarget = "gfx1152";

    isImpermanent = true;
    persistFolder = "/persist";

    # Functionality
    useNeovimTerminal = true;
    useAtticCache = false;
    useYubikey = true;

    # Desktop
    useWayland = true;
    useWindowManager = true;
    scaling = "2";
    wallpaper = "${inputs.nix-assets}/images/wallpapers/astronaut.webp";
    defaultDesktop = "niri-uwsm";
  };
}
