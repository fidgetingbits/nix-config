{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.document;
in
{
  options.${namespace}.document.enable = lib.mkEnableOption "document editing and conversion tools";

  config = lib.mkIf cfg.enable {
    home.packages =
      (lib.attrValues {
        inherit (pkgs)
          # document editing
          libreoffice # word, excel, etc

          # document conversion
          pandoc
          noto-fonts-cjk-sans
          ;
      })
      ++ [
        # texliveSmall is scheme-small
        (pkgs.texliveSmall.withPackages (
          ps:
          lib.attrValues {
            inherit (ps)
              latexmk
              collection-luatex
              collection-xetex
              collection-langcjk
              cjk
              fontspec
              unicode-math
              xecjk
              ctex
              luatexja
              ;
          }
        ))
      ];

    programs.zsh.shellAliases = {
      # Handles Chinese, European characters, etc together fine
      # Add -o output.pdf input.md  to the end
      md2pdf = "pandoc -f markdown+hard_line_breaks --pdf-engine=typst -V mainfont='Liberation Sans' -V CJKmainfont='Noto Sans CJK SC'";
    };
  };
}
