{ inputs, ... }:
{
  hostSpec = {
    hostName = "ossa";
    primaryUsername = "aa";

    # System type flags
    isWork = false;
    isDevelopment = true;
    useAgents = true;
    isRoaming = true;
    isAdmin = true;
    isAutoStyled = true;
    isProduction = true;

    isAMDGpu = true;
    useRocm = true;
    rocmTarget = "gfx1150";

    isImpermanent = true;
    useRemoteUnlock = true;

    # Functionality
    useNeovimTerminal = true;
    useAtticCache = true;
    useLanBuildServers = true;
    useYubikey = true;
    useLanBuilders = false; # NOTE: Use only when network is slow

    # Desktop
    useWayland = true;
    useWindowManager = true;
    scaling = "2";
    wallpaper = "${inputs.nix-assets}/images/wallpapers/astronaut.webp";
    defaultDesktop = "niri-uwsm";
  };
}
