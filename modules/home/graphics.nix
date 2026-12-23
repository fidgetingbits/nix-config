{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.graphics;
in
{
  options.${namespace}.graphics.enable = lib.mkEnableOption "image and diagram editors";

  config = lib.mkIf cfg.enable {
    home.packages = lib.attrValues {
      inherit (pkgs)
        gimp # image editor
        drawio # vector diagram editor
        img-cat # image to ansi
        chafa # png to sixel
        ;
      inherit (pkgs.introdus)
        drawio-export-all # helper for mass image extraction
        ;
    };
  };
}
