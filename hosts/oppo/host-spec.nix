{ inputs, ... }:
{
  # Host Specification
  hostSpec = {
    # Read current directory to get the host name
    hostName = "oppo";
    primaryUsername = "aa";
    isWork = false;
    useYubikey = true;
    isAutoStyled = true;
    wifi = false;
    useNeovimTerminal = true;
    hdr = true;
    scaling = "2";
    isProduction = true;
    isDevelopment = false;
    isIntrodusDev = false;
    isImpermanent = true;

    defaultDesktop = "niri-uwsm";
    persistFolder = "/persist";
    useWayland = true;
    users = [
      "aa"
      "media"
    ];
    wallpaper = "${inputs.nix-assets}/images/wallpapers/spirited_away_reflection.webp";
    isAMDGpu = true;
    useRocm = true;
    rocmTarget = "gfx1201";
  };

}
