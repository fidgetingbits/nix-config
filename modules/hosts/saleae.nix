{
  config,
  pkgs,
  lib,
  namespace,
  ...
}:
{
  options.${namespace}.saleae.enable = lib.mkEnableOption "Saleae logic analyzer tools";

  config = lib.mkIf config.${namespace}.saleae.enable {
    environment.systemPackages = with pkgs; [
      pulseview
      sigrok-cli
    ];
    services.udev.extraRules = ''
      ATTRS{idProduct}=="3881", ATTRS{idVendor}=="0925", MODE="660", GROUP="plugdev", SYMLINK+="saleae"
    '';
    users.extraUsers.${config.hostSpec.primaryUsername}.extraGroups = [
      "plugdev"
    ];
    users.extraGroups = {
      plugdev = { };
    };
  };
}
