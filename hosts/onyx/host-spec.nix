{ inputs, ... }:
{
  hostSpec = {
    hostName = "onyx";
    # ec uses the laptop, aa only administers it remotely
    users = [
      "aa"
      "ec"
    ];
    primaryUsername = "aa";
    primaryDesktopUsername = "ec";

    # System type flags
    isWork = false;
    isDevelopment = false;
    isProduction = true;
    isRemote = true;
    isRoaming = true;
    isImpermanent = true;

    # Functionality
    useYubikey = true; # For aa. ec has no key registered, so keeps using a password
    useNeovimTerminal = false;
    useAtticCache = false;

    # Desktop
    useWayland = true;
    useWindowManager = true;
    isAutoStyled = true;
    theme = "catppuccin-latte";
    hdr = true;
    scaling = "2";
    wallpaper = "${inputs.nix-assets}/images/wallpapers/astronaut.webp";
    defaultDesktop = "niri-uwsm";
  };
}
