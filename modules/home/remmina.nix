{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.remmina;
in
{
  options.${namespace}.remmina.enable = lib.mkEnableOption "Remmina remote desktop client";

  config = lib.mkIf cfg.enable {
    # FIXME(remmina): To setup the module use ~/.local/share/remmina and ~/.config/remmina
    # First check github for other peoples modules though
    home.packages = [ pkgs.remmina ];
  };
}
