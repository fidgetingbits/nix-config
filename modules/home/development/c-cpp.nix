{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.development;
in
{
  config = lib.mkIf cfg.enable {
    home = {
      packages = lib.attrValues (
        {
          inherit (pkgs)
            clang-tools # Provides clangd lsp
            ;
        }
        // {
          inherit (pkgs)
            bear # For creating compilation databases for clangd
            cscope
            universal-ctags
            ;
        }
      );
      file.".clang-format".source =
        let
          yamlFormat = pkgs.formats.yaml { };
        in
        yamlFormat.generate "clang-format" {
          BasedOnStyle = "LLVM";
          IndentWidth = 4;
          IndentCaseLabels = true;
          AlignConsecutiveDeclarations = true;
        };
    };
  };
}
