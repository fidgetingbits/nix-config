{
  lib,
  config,
  osConfig,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.p10k;
  flavor = if osConfig.hostSpec.theme == "catppuccin-latte" then "latte" else "mocha";
in
{
  options.${namespace}.p10k.enable = lib.mkEnableOption "Enable powerlevel10k for zsh";
  config = lib.mkIf cfg.enable {
    programs.zsh = {

      initContent = lib.mkBefore ''
        # Enable osc133 code for neovim [[ and ]] prompt jumping motions
        typeset -g POWERLEVEL9K_TERM_SHELL_INTEGRATION=true
        # Enable Powerlevel10k instant prompt. Should stay close to the top of ~/.zshrc.
        # Initialization code that may require console input (password prompts, [y/n]
        # confirmations, etc.) must go above this block; everything else may go below.
        if [[ -r "''${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-''${(%):-%n}.zsh" ]]; then
          source "''${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-''${(%):-%n}.zsh"
        fi
        # Prevent redraw noise when switching between neovim terminal modes
      '';
      plugins = [
        # This enables powerlevel10k itself
        {
          name = "powerlevel10k";
          src = pkgs.zsh-powerlevel10k;
          file = "share/zsh-powerlevel10k/powerlevel10k.zsh-theme";
        }
        # This enables our custom theme
        {
          name = "powerlevel10k-config";
          src = ./.;
          file = "p10k.zsh.theme"; # NOTE: Don't use .zsh because of shfmt barfs on it, and can't ignore files
        }

        # FIXME: Make this only apply if we are using catppuccin
        {
          name = "p10k-catppuccin-theme";
          src = ./.;
          file = "${flavor}.p10k.zsh.theme"; # NOTE: Don't use .zsh because of shfmt barfs on it, and can't ignore files
        }
      ];
    };
  };
}
