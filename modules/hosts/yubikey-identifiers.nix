# My keys. Kept apart from yubikey.nix, which the minimal installer also loads.
{ config, lib, ... }:
{
  yubikey = lib.mkIf config.hostSpec.useYubikey {
    enable = lib.mkDefault true;
    identifiers = {
      dade = 14555289;
      dark = 17267175;
      drzt = 17230945;
      desi = 4103508;
      derp = 4103540;
    };
  };
}
