{
  pkgs,
  lib,
  namespace,
  ...
}:
{
  imports = map (f: lib.custom.relativeToRoot "home/common/optional/${f}") [
    "sops.nix"

    "audio-tools.nix"
    "development"
    "helper-scripts"
    "gpg.nix"
    "ghostty.nix"
    "media.nix"
    "networking/protonvpn.nix"

    "desktop"
    "gnome-terminal.nix"
    "fcitx5"

    # Maybe more role-specific stuff
    "document.nix" # document editing
    "gui-utilities.nix" # core for any desktop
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
    atuin = {
      enable = true;
      sync.enable = true;
    };
    language-learning.enable = true;
  };
  introdus.firefox.autoRestart = true;
}
