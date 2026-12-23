{
  config,
  lib,
  osConfig,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.reversing;
in
{
  imports = lib.custom.scanPaths ./.;

  options.${namespace}.reversing.enable = lib.mkEnableOption "reverse engineering tools";

  config = lib.mkIf cfg.enable {
    home.packages = lib.optionals osConfig.hostSpec.isWork (
      lib.attrValues {
        inherit (pkgs.introdus)
          diaphora
          ;
      }
    );
  };
}
