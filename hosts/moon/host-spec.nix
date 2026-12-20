{ inputs, ... }:
{
  hostSpec = {
    hostName = "moon";
    users = [
      "admin"
      "ca"
    ];
    primaryUsername = "admin";
    primaryDesktopUsername = "ca";
    # FIXME: deprecate this
    username = "admin";

    # System type flags
    isWork = false;
    isProduction = true;
    isRemote = true;
    isImpermanent = true;

    # Functionality
    # FIXME: Separate this out to allow yubikey for incoming auth but not physical yubikey plugged in
    useYubikey = false;
    useNeovimTerminal = true;
    useAtticCache = false;

    # Graphical
    defaultDesktop = "gnome";
    useWayland = true;
    hdr = true;
    scaling = "2";
    isAutoStyled = true;
    wallpaper = "${inputs.nix-assets}/images/wallpapers/botanical_garden.webp";
    persistFolder = "/persist";
    timeZone = "America/Edmonton";
  };

}
