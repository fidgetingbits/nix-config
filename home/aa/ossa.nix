{
  config,
  pkgs,
  lib,
  osConfig,
  outputs,
  namespace,
  ...
}:
let
  inherit (lib.custom.microvm) mapHostMicrovms;
in
{
  imports = [
    ./common/workstation.nix
  ];

  home.packages = lib.attrValues {
    inherit (pkgs)
      ntfs3g
      immich-cli
      claude-agent-acp
      ;
    inherit (pkgs.introdus)
      cyberpower-pdu
      ;
    inherit (pkgs.unstable)
      proton-authenticator
      ;
  };

  # for systems that don't support yubikey, as well as microvms, etc
  sops.secrets."keys/ssh/ed25519" = {
    path = "${config.home.homeDirectory}/.ssh/id_ed25519";
  };

  # FIXME: Could setup some sort of auto-upload to immich for dumping into a specific folder
  # like https://github.com/kiriwalawren/dotnix/blob/2f8d698c88fdb8ed260be077f4b2bbd00fdb063b/modules/system/immich-upload.nix#L39
  home.sessionVariables.IMMICH_INSTANCE_URL = "https://immich.ooze.${osConfig.hostSpec.domain}";

  programs.zsh.initContent =
    lib.mkAfter
      # bash
      ''
        export GHCHERRY_TOKEN=$(cat ${config.sops.secrets."tokens/ghcherry".path})
        export OPENAI_API_KEY=$(cat ${config.sops.secrets."tokens/openai".path})
        export ANTHROPIC_API_KEY=$(cat ${config.sops.secrets."tokens/anthropic".path})
        export GEMINI_API_KEY=$(cat ${config.sops.secrets."tokens/google".path})
        export NVIDIA_API_KEY=$(cat ${config.sops.secrets."tokens/nvidia".path})
        export LLAMA_SWAP_API_KEY="foo"
      '';

  ${namespace} = {
    llm = {
      agents.enable = true;
      utils.enable = true;
    };
    fcitx5.enable = true;
    ebooks.enable = true;
    remmina.enable = true;
    chat.enable = true;
    language-learning.enable = true;
    rclone.wiki.enable = true;
    secretspec = {
      enable = true;
      tools = {
        gh = {
          package = pkgs.gh;
          env.GH_TOKEN = "github";
        };
        hf = {
          package = pkgs.unstable.python3Packages.huggingface-hub;
          env.HF_TOKEN = "huggingface";
        };
        nixpkgs-review = {
          package = pkgs.nixpkgs-review;
          env.GITHUB_TOKEN = "github";
        };
        immich = {
          package = pkgs.immich-cli;
          env.IMMICH_API_KEY = "immich";
        };
      };
    };
  };

  # https://github.com/FrameworkComputer/linux-docs/blob/87e682ee85eca8b74f5869458f8ffbebc714cb86/easy-effects/README.md?plain=1#L4
  # Official: https://raw.githubusercontent.com/FrameworkComputer/linux-docs/main/easy-effects/fw16-easy-effects.json
  services.easyeffects = {
    enable = true;
    preset = "easyeffects-fw16";
    extraPresets = {
      "easyeffects-fw16" =
        pkgs.fetchurl {
          url = "https://raw.githubusercontent.com/FrameworkComputer/linux-docs/main/easy-effects/fw16-easy-effects.json";
          sha256 = "sha256-Te8S9DsG5P/NuNk5WE6mSB/DjHS+rKjOFRN7mDEVg8g=";
        }
        |> lib.readFile
        # nixfmt hack
        |> lib.fromJSON;
    };
  };

  # Automatic ssh entries for oedo microvms on shared network
  programs.ssh.settings =
    mapHostMicrovms outputs.nixosConfigurations.oedo.config.microvm.vms (vmSpecs: {
      "${vmSpecs.name}" = {
        match = "host ${vmSpecs.name}";
        hostname = vmSpecs.ip;
        port = vmSpecs.sshPort;
        inherit (vmSpecs) user;
        identityFile = "${config.home.homeDirectory}/.ssh/id_ed25519";
      };
    })
    |> lib.mergeAttrsList;

  programs.anki.enable = true; # see module

  # catppuccin makes some fields unreadable for whatever reason
  stylix.targets.anki.enable = false;
}
