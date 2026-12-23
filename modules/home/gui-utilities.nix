{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.gui-utilities;
in
{
  options.${namespace}.gui-utilities.enable = lib.mkEnableOption "core GUI utilities for any desktop";

  config = lib.mkIf cfg.enable {
    home.packages = lib.attrValues {
      inherit (pkgs)
        copyq
        ;
    };
  };
}
