{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.audio-tools;
in
{
  options.${namespace}.audio-tools.enable = lib.mkEnableOption "audio recording and editing tools";

  config = lib.mkIf cfg.enable {
    home.packages = lib.attrValues { inherit (pkgs) obs-studio audacity; };
  };
}
