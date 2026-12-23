{
  inputs,
  config,
  lib,
  pkgs,
  osConfig,
  namespace,
  ...
}:
{
  imports = map (f: lib.custom.relativeToRoot "home/common/optional/${f}") [
    # "vscode"
    "sops.nix"
    "work.nix"

    # Tied to an enable probably
    "desktop"
  ];

  home.packages =
    (lib.attrValues {
      inherit (pkgs)
        burpsuite
        ;
      inherit (pkgs.introdus)
        easylkb
        slideshare-downloader
        cyberpower-pdu
        ;
    })
    ++ [
      (pkgs.long-rsync.overrideAttrs (_: {
        recipients = osConfig.hostSpec.email.olanAdmins;
        deliverer = osConfig.hostSpec.email.notifier;
        sshPort = osConfig.hostSpec.networking.ports.tcp.ssh;
      }))
    ];

  introdus.services.awww = {
    enable = true;
    interval = lib.custom.time.days 1;
    wallpaperDir = "${config.home.homeDirectory}/images/wallpaper/catppuccin-mocha";
  };

  services.snixembed.enable = osConfig.hostSpec.voiceCoding;
  ${namespace} = {
    helper-scripts.enable = true;
    development.enable = true;
    aws.enable = true;
    gpg.enable = true;
    audio-tools.enable = true;
    media.enable = true;
    graphics.enable = true;
    remmina.enable = true;
    chat.enable = true;
    reversing.enable = true;
    ghostty.enable = true;
    gnome-terminal.enable = true;
    atuin = {
      enable = true;
      sync.enable = true;
    };
    yazi.enable = true;
    wine.enable = true;
    settings.work.enable = osConfig.hostSpec.isWork;
  };

  # talon = {
  #   enable = true;
  #   autostart = lib.mkForce true;
  # };

  sops = {
    secrets = {
      # for systems that don't support yubikey
      "keys/ssh/ed25519" = {
        path = "${config.home.homeDirectory}/.ssh/id_ed25519";
      };
    };
  };

  home.file = {
    ".ssh/id_ed25519.pub".source = "${lib.toString inputs.nix-secrets}/keys/oedo/id_ed25519.pub";
  };

}
