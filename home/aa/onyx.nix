{
  outputs,
  config,
  pkgs,
  lib,
  osConfig,
  namespace,
  ...
}:
let
  inherit (lib.custom.microvm) mapHostMicrovms;
in
{
  imports = map (f: lib.custom.relativeToRoot "home/common/optional/${f}") [
    #"vscode"
    "sops.nix"

    # === Window Managers ===
    "desktop/"
  ];

  ${namespace} = {
    development.enable = true;
    aws.enable = true;
    helper-scripts.enable = true;
    gpg.enable = true;
    fcitx5.enable = true;
    audio-tools.enable = true;
    ghostty.enable = true;
    gnome-terminal.enable = true;
    media.enable = true;
    graphics.enable = true;
    ebooks.enable = true;
    protonvpn.enable = true;
    remmina.enable = true;
    document.enable = true;
    gui-utilities.enable = true;
    chat.enable = true;
    reversing.enable = true;
    atuin = {
      enable = true;
      sync.enable = true;
    };
    yazi.enable = true;
  };
  # ${namespace}.llm.cli-tools.enable = true;

  home.packages =
    lib.attrValues {
      inherit (pkgs)
        ntfs3g
        ;
      inherit (pkgs.introdus)
        easylkb
        cyberpower-pdu
        ;
      inherit (pkgs.unstable)
        proton-authenticator
        ;
    }
    ++ [
      (pkgs.long-rsync.overrideAttrs (_: {
        recipients = osConfig.hostSpec.email.olanAdmins;
        deliverer = osConfig.hostSpec.email.notifier;
        sshPort = osConfig.hostSpec.networking.ports.tcp.ssh;
      }))
    ];

  home.sessionVariables = {
    # This variable prevents the following from being spammed to the console constantly:
    # "MESA: warning: Support for this platform is experimental with Xe KMD, bug reports may be ignored."
    # See https://docs.mesa3d.org/envvars.html for details
    MESA_LOG_FILE = "/dev/null";
  };

  stylix = {
    cursor = lib.mkForce {
      name = lib.mkForce "catppuccin-mocha-light-cursors";
      package = lib.mkForce pkgs.catppuccin-cursors.mochaLight;
      size = lib.mkForce 40;
    };
    targets.neovide.enable = true;
  };

  # Automatic ssh entries for oedo/ossa microvms on shared network
  programs.ssh.settings =
    [
      "oedo"
      "ossa"
    ]
    |> map (
      host:
      (
        mapHostMicrovms outputs.nixosConfigurations.${host}.config.microvm.vms (vmSpecs: {
          "${vmSpecs.name}" = {
            match = "host ${vmSpecs.name}";
            hostname = vmSpecs.ip;
            port = vmSpecs.sshPort;
            inherit (vmSpecs) user;
            identityFile = "${config.home.homeDirectory}/.ssh/id_ed25519";
          };
        })
        |> lib.mergeAttrsList
      )
    )
    |> lib.mergeAttrsList;
}
