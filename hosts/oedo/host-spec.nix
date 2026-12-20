{ lib, ... }:
let
  inherit (lib.custom) highPrio;
in
{
  hostSpec = {
    hostName = "oedo";
    primaryUsername = "aa";
    isWork = false;
    voiceCoding = false;
    useYubikey = true;
    wifi = true;
    useNeovimTerminal = true;
    persistFolder = "/persist";
    isImpermanent = true;
    isProduction = true;
    isAutoStyled = true;
    isDevelopment = true;
    isAdmin = true;

    useAtticCache = highPrio true;

    useWayland = true;
    defaultDesktop = "niri-uwsm";

    isAMDGpu = true;
    useRocm = true;
    rocmTarget = "gfx1151";
  };
}
