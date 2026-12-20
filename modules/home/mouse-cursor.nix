{
  pkgs,
  lib,
  osConfig,
  ...
}:
{
  # The stylix HM module is always present (see modules/hosts/auto-styling.nix)
  config = lib.mkIf osConfig.hostSpec.isAutoStyled {
    stylix = {
      # cursor = (
      #   lib.mkOverride 200 {
      #     package = pkgs.rose-pine-cursor;
      #     name = "BreezeX-RosePine-Linux";
      #     size = 30;
      #   }
      # );

      cursor = lib.mkForce {
        name = "Breeze_Hacked";
        package = pkgs.breeze-hacked-cursor-theme;
        size = 30;
      };
    };
  };
}
