{
  config,
  pkgs,
  lib,
  namespace,
  ...
}:
{
  options.${namespace}.scanner.enable = lib.mkEnableOption "scanner support";

  config = lib.mkIf config.${namespace}.scanner.enable {
    hardware.sane.enable = true; # enables support for SANE scanners
    services.udev.packages = [ pkgs.sane-airscan ];
    services.ipp-usb.enable = true;
    hardware.sane.extraBackends = [ pkgs.sane-airscan ];
    users.users.${config.hostSpec.primaryUsername}.extraGroups = [
      "scanner"
      "lp"
    ];
  };
}
