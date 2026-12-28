# A plain desktop for browsing, media and the odd text file, without any of the
# workstation or development tools. Users opt in themselves.
{
  config,
  lib,
  namespace,
  ...
}:
{
  options.${namespace}.roles.simple-desktop.enable = lib.mkEnableOption "the simple desktop role";

  config = lib.mkIf config.${namespace}.roles.simple-desktop.enable {
    ${namespace} = {
      desktop.enable = lib.mkDefault true;
      fcitx5.enable = lib.mkDefault true; # Chewing, toggled with Alt+Space
      ghostty.enable = lib.mkDefault true;
      llm.assistants.enable = lib.mkDefault true; # Antigravity and Codex
      media.enable = lib.mkDefault true; # Spotify
      niri.startupCommands = lib.mkDefault [ ];
      text-editor = {
        enable = lib.mkDefault true;
        default = lib.mkDefault true;
      };
    };

    # Drop the voxtype and yubikey plugins, and their bar widgets
    programs.noctalia.settings = {
      plugins = {
        enabled = lib.mkForce [ ];
        source = lib.mkForce [ ];
      };
      bar.widgets.end = lib.mkForce [
        "tray"
        "notifications"
        "clipboard"
        "bluetooth"
        "volume"
        "brightness"
        "battery"
        "network"
      ];
    };
  };
}
