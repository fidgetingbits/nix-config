{
  pkgs,
  lib,
  namespace,
  ...
}:
{
  imports = map (f: lib.custom.relativeToRoot "home/common/optional/${f}") [
    "sops.nix"

    "desktop"
  ];

  home.packages = lib.attrValues {
    inherit (pkgs)
      openrgb-with-all-plugins # for controlling RGB devices
      ffmpeg # mp4 -> gif conversion, etc
      amdgpu_top # AMD GPU monitoring
      ;

    inherit (pkgs.introdus)
      wolven-kit-cli
      ;
  };

  # FIXME: Make this gnome-specific
  dconf.settings = {
    "org/gnome/settings-daemon/plugins/power" = {
      power-button-action = lib.mkForce "suspend";
    };
  };
  ${namespace} = {
    development.enable = true;
    helper-scripts.enable = true;
    gpg.enable = true;
    fcitx5.enable = true;
    audio-tools.enable = true;
    ghostty.enable = true;
    media.enable = true;
    protonvpn.enable = true;
    gnome-terminal.enable = true;
    document.enable = true;
    gui-utilities.enable = true;
    atuin = {
      enable = true;
      sync.enable = true;
    };
    language-learning.enable = true;
  };
  introdus.firefox.autoRestart = true;
}
