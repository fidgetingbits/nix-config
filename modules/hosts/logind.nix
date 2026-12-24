# https://github.com/asus-linux-drivers/asus-fliplock-driver
{
  pkgs,
  config,
  lib,
  namespace,
  ...
}:
{
  options.${namespace}.logind.enable = lib.mkEnableOption "suspend on lid close and power key";

  config = lib.mkIf config.${namespace}.logind.enable {
    environment.systemPackages = [
      pkgs.libinput # debug events
      pkgs.acpid # debug acpi events
    ];
    services.acpid.enable = true;
    services.logind = {
      settings.Login = {
        HandlePowerKey = "suspend";
        HandleLidSwitch = "suspend";
        HandleLidSwitchExternalPower = "suspend";
      };
    };
  };
}
