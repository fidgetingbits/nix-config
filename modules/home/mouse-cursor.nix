{
  config,
  pkgs,
  lib,
  osConfig,
  namespace,
  ...
}:
let
  cursors = {
    breeze-hacked = {
      name = "Breeze_Hacked";
      package = pkgs.breeze-hacked-cursor-theme;
      size = 30;
    };
    catppuccin = {
      name = "catppuccin-mocha-light-cursors";
      package = pkgs.catppuccin-cursors.mochaLight;
      size = 40;
    };
  };
in
{
  options.${namespace}.mouseCursor = lib.mkOption {
    type = lib.types.enum (lib.attrNames cursors);
    default = "breeze-hacked";
    description = "Mouse cursor theme on auto-styled hosts";
  };

  # The stylix HM module is always present (see modules/hosts/auto-styling.nix)
  config = lib.mkIf osConfig.hostSpec.isAutoStyled {
    stylix.cursor = lib.mkForce cursors.${config.${namespace}.mouseCursor};
  };
}
