# Currently shared by ossa and twig, but mean to just be generic workstation setup.
# FIXME: Probably still worth abstracting further into roles and more broken out stuff...
{
  config,
  pkgs,
  lib,
  osConfig,
  namespace,
  ...
}:
{
  imports = map (f: lib.custom.relativeToRoot "home/common/optional/${f}") [
    "sops.nix"

    # === Window Managers ===
    "desktop"
  ];

  home.packages = [
    pkgs.introdus.easylkb
    (pkgs.long-rsync.overrideAttrs (_: {
      recipients = osConfig.hostSpec.email.olanAdmins;
      deliverer = osConfig.hostSpec.email.notifier;
      sshPort = osConfig.hostSpec.networking.ports.tcp.ssh;
    }))
  ];

  home.file.".config/nox/nox.toml".source = (pkgs.formats.toml { }).generate "config.toml" {
    # auto_refresh_cache = true;
    # cache_dir = "/home/aa/.cache/nox";
    # cache_duration = "1week";
    # enable_logging = true;
    # log_file = "/home/aa/.local/share/nox/nox.log";
    # log_level = "error";
    sources = [
      {
        name = "NixOS";
        url = "https://nixos.org/manual/nixos/stable/options";
        version_url = "https://nixos.org/manual/nixos/stable/";
      }
      {
        name = "NixOS Unstable";
        url = "https://nixos.org/manual/nixos/unstable/options";
        version_url = "https://nixos.org/manual/nixos/unstable/";
      }
      {
        name = "Home Manager";
        url = "https://nix-community.github.io/home-manager/options.xhtml";
        version_url = "https://nix-community.github.io/home-manager/";
      }
      {
        name = "Home Manager NixOS";
        url = "https://nix-community.github.io/home-manager/nixos-options.xhtml";
        version_url = "https://nix-community.github.io/home-manager/";
      }
      # {
      #   name = "Home Manager Nix-Darwin";
      #   url = "https://nix-community.github.io/home-manager/nix-darwin-options.xhtml";
      #   version_url = "https://nix-community.github.io/home-manager/";
      # }
      # {
      #   name = "Nix-Darwin";
      #   url = "https://nix-darwin.github.io/nix-darwin/manual/index.html";
      # }
      {
        name = "Nix Built-ins";
        url = "https://nix.dev/manual/nix/2.28/language/builtins.html";
      }
    ];
    use_cache = true;
  };

  # for systems that don't support yubikey, as well as microvms, etc
  sops.secrets."keys/ssh/ed25519" = {
    path = "${config.home.homeDirectory}/.ssh/id_ed25519";
  };

  # This variable prevents the following from being spammed to the console constantly:
  # "MESA: warning: Support for this platform is experimental with Xe KMD, bug reports may be ignored."
  # See https://docs.mesa3d.org/envvars.html for details
  home.sessionVariables.MESA_LOG_FILE = "/dev/null";

  ${namespace} = {
    development.enable = true;
    helper-scripts.enable = true;
    gpg.enable = true;
    audio-tools.enable = true;
    ghostty.enable = true;
    media.enable = true;
    graphics.enable = true;
    protonvpn.enable = true;
    document.enable = true;
    gui-utilities.enable = true;
    reversing.enable = true;
    yazi.enable = true;
    wine.enable = true;
    llm.cli-tools.enable = true;
    dictation.enable = true;
  };

  stylix = {
    cursor = lib.mkForce {
      name = lib.mkForce "catppuccin-mocha-light-cursors";
      package = lib.mkForce pkgs.catppuccin-cursors.mochaLight;
      size = lib.mkForce 40;
    };
    targets.neovide.enable = true;
  };

  programs.firefox.package = pkgs.unstable.firefox;
}
