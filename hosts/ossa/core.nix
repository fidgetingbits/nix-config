{ lib, ... }:
{
  introdus.system.initrd-wifi = {
    enable = true;
    interface = "wlp191s0";
    drivers = [
      "mt7925e"
    ];
    # A string, so that the file is part of the system closure. The bootloader
    # installer copies it into the initrd
    configFile = "${lib.custom.relativeToRoot "secrets/wpa_supplicant-olan.conf"}";
  };
}
