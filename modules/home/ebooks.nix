{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.ebooks;
in
{
  options.${namespace}.ebooks.enable = lib.mkEnableOption "ebook management (calibre)";

  config = lib.mkIf cfg.enable {
    # FIXME: 2026.10.22 speechSupport is is busted on unstable
    home.packages = [ (pkgs.unstable.calibre.override { speechSupport = false; }) ];
  };
}
