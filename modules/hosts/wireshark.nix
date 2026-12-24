{
  config,
  pkgs,
  lib,
  namespace,
  ...
}:
{
  options.${namespace}.wireshark.enable = lib.mkEnableOption "wireshark with USB capture";

  config = lib.mkIf config.${namespace}.wireshark.enable {
    boot.kernelModules = [ "usbmon" ];

    programs.wireshark = {
      enable = true;
      package = pkgs.unstable.wireshark;
      dumpcap.enable = true;
      usbmon.enable = true;
    };

    users.users.${config.hostSpec.primaryUsername} = {
      extraGroups = [ "wireshark" ];
    };
  };
}
