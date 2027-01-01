{ inputs, ... }:
{
  # Host Specification
  hostSpec = {
    # Read current directory to get the host name
    hostName = "oppo";
    primaryUsername = "aa";
    primaryDesktopUsername = "media"; # Logged in automatically
    isWork = false;
    useYubikey = true;
    isAutoStyled = true;
    theme = "catppuccin-latte";
    wifi = false;
    useNeovimTerminal = true;
    hdr = true;
    scaling = "2";
    isProduction = true;
    isDevelopment = false;
    isIntrodusDev = false;
    isImpermanent = true;
    useRemoteUnlock = true;

    defaultDesktop = "umbriel";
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
