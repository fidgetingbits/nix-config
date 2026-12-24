{
  pkgs,
  lib,
  config,
  namespace,
  ...
}:
{
  options.${namespace}.iphone-backup.enable = lib.mkEnableOption "iPhone access and backup tools";

  config = lib.mkIf config.${namespace}.iphone-backup.enable {
    # Read iphones (see also ifuse?) https://nixos.wiki/wiki/IOS
    services.usbmuxd = {
      enable = true;
      package = pkgs.usbmuxd2; # Failing to connect to iphone 15
    };
    environment.systemPackages = lib.attrValues {
      inherit (pkgs) ifuse libimobiledevice idevicerestore;
    };
  };
}
