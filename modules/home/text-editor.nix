# A plain text editor with no learning curve, as an alternative to neovim
{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.text-editor;
in
{
  options.${namespace}.text-editor = {
    enable = lib.mkEnableOption "GNOME Text Editor";
    default = lib.mkEnableOption "opening text files with it by default";
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ pkgs.gnome-text-editor ];
    introdus.xdg.editors = lib.mkIf cfg.default [ "org.gnome.TextEditor.desktop" ];
  };
}
