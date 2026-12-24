{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
{
  options.${namespace}.webcam.enable = lib.mkEnableOption "webcam tools";

  config = lib.mkIf config.${namespace}.webcam.enable {
    home.packages = [ pkgs.v4l-utils ];
  };
}
