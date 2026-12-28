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
  imports = lib.custom.scanPaths ./.;

  options.${namespace}.development.enable = lib.mkEnableOption "development tools and git setup";

  config = lib.mkIf cfg.enable {
    home.packages = lib.flatten [
      (lib.attrValues {
        inherit (pkgs)
          # Development
          devenv # nixpkgs-unstable's fails to build with libgit2 2.0
          direnv
          act # github workflow runner
          gh # github cli
          glab # gitlab cli
          yq-go # Parser for Yaml and Toml Files, that mirrors jq
          git-crypt
          # reversing
          radare2
          binwalk

          # nix
          nixpkgs-review

          # networking
          nmap

          # Diffing
          difftastic

          # serial debugging
          screen
          picocom

          # Standard man pages for linux API
          man-pages
          man-pages-posix

          # rust (global for when browsing public projects)
          cargo
          rust-analyzer
          rustc
          ;
        inherit (pkgs.unstable)
          # Development
          imhex
          ;
      })

      (
        (lib.attrValues {
          inherit (pkgs)
            gdb
            # pwndbg
            # gef
            #bata24-gef
            pe-bear
            #binexport
            #bindiff

            # windows
            clippy
            ;
        }
          # ++ [
          # pkgs.bindiff.override
          # { enableIDA = false; } # NOTE: This requires manual setup if enabled
          # ]
        )
      )
    ];

    # FIXME: This should merge the introdus defaults probably instead of repeating
    home.file.".editorconfig".text = ''
      root = true

      [*]
      end_of_line = lf
      insert_final_newline = true
      indent_style = space
      indent_size = 4
      insert_final_newline = true

      charset = utf-8
      trim_trailing_whitespace = true

      [*.{nix,lua}]
      indent_style = space
      indent_size = 2

      [justfile]
      indent_style = space
      indent_size = 4

      [*.{yaml,yml}]
      indent_style = space
      indent_size = 2

      [*.sh]
      indent_size = 4

      [Makefile]
      indent_style = tab

      [*.{puml.md,puml,iuml,uml,pu,plantuml}]
      indent_size = 2
    '';

    programs.zsh.initContent =
      # bash
      ''
        eval "$(devenv hook zsh)"
      '';

    xdg = {
      # Disable pwntools auto-update
      configFile."pwn.conf".text = ''
        [update]
        interval=never
      '';
    };

  };
}
