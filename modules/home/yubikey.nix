{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.yubikey;
in
{
  options.${namespace}.yubikey.enable =
    lib.mkEnableOption "YubiKey management tools and touch sounds";

  config = lib.mkIf cfg.enable {
    home.packages = lib.attrValues {
      inherit (pkgs)
        yubioath-flutter
        yubikey-personalization
        yubikey-manager
        yubico-piv-tool
        ;
    };

    introdus.services.yubikey-touch-detector.sound = {
      selection = "shuffle";
      sounds = {
        draw-it-again = {
          gain = 90;
        };
        find-me-when-you-wake-up = {
          gain = 125;
        };
        mr-dugan = {
          gain = 125;
        };
        only-the-penitent-man = {
          gain = 90;
        };
        sorry-dave = {
          gain = 120;
        };
        stupidest-combination = {
          gain = 115;
        };
        to-mars = {
          gain = 75;
        };
      };
    };
  };
}
