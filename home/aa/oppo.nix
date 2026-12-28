{
  pkgs,
  lib,
  namespace,
  ...
}:
{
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
    fcitx5.enable = true;
    gnome-terminal.enable = true;
    language-learning.enable = true;
    llm.assistants.enable = true;
    text-editor.enable = true;
  };
  introdus.firefox.autoRestart = true;
}
