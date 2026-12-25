{
  lib,
  pkgs,
  inputs,
  config,
  osConfig,
  secrets,
  namespace,
  ...
}:
let
  sopsFolder = (lib.toString inputs.nix-secrets) + "/sops";
  homeDirectory = config.home.homeDirectory;
  yubikeys = [
    "dade"
    "drzt"
    "dark"
    "derp"
    "desi"
  ];

  # Exists in $XDG_RUNTIME_DIR/id_dade
  yubikeySecrets = lib.optionalAttrs osConfig.hostSpec.useYubikey (
    lib.attrsets.mergeAttrsList (
      lib.lists.map (name: {
        "keys/ssh/${name}" = {
          sopsFile = "${sopsFolder}/shared.yaml";
          path = "${homeDirectory}/.ssh/id_${name}";
        };
      }) yubikeys
    )
  );

  fido2Identities = "${lib.toString inputs.nix-secrets}/keys/yubikeys/age-fido2.txt";
  useFido2 = osConfig.hostSpec.useYubikey && lib.pathExists fido2Identities;
  fido2KeyFile = "${config.xdg.configHome}/sops/age/fido2.txt";

  workSecrets = "${sopsFolder}/work.yaml";
  workSopsSecrets = lib.optionalAttrs osConfig.hostSpec.isWork (
    secrets.work.sops workSecrets homeDirectory sopsFolder
  );
in
{
  options.${namespace}.sops.enable =
    lib.mkEnableOption "the per-host and shared sops secrets for this user";

  config = lib.mkIf config.${namespace}.sops.enable {
    sops = {
      # This is pre-populated by the host sops module
      age.keyFile = "${homeDirectory}/.config/sops/age/keys.txt";

      defaultSopsFile = "${sopsFolder}/${osConfig.hostSpec.hostName}.yaml";
      validateSopsFiles = false;

      secrets =
        lib.optionalAttrs (osConfig.hostSpec.isLocal || osConfig.hostSpec.useAtticCache) {
          "keys/git-crypt" = {
            sopsFile = "${sopsFolder}/olan.yaml";
          };
        }
        // lib.optionalAttrs osConfig.hostSpec.isDevelopment {
          # public read token for nixpkgs-review, etc
          "tokens/github" = {
            sopsFile = "${sopsFolder}/development.yaml";
          };
          "tokens/ghcherry" = {
            sopsFile = "${sopsFolder}/development.yaml";
          };
        }
        // lib.optionalAttrs osConfig.hostSpec.useAgents {
          # LLM tokens, use agents.yaml since it's shared elsewhere
          # FIXME: This should be automated and synced with other usages in
          # config
          "tokens/openai" = {
            sopsFile = "${sopsFolder}/agents.yaml";
          };
          "tokens/anthropic" = {
            sopsFile = "${sopsFolder}/agents.yaml";
          };
          "tokens/google" = {
            sopsFile = "${sopsFolder}/agents.yaml";
          };
          "tokens/deepseek" = {
            sopsFile = "${sopsFolder}/agents.yaml";
          };
          "tokens/openrouter" = {
            sopsFile = "${sopsFolder}/agents.yaml";
          };
          "tokens/nvidia" = {
            sopsFile = "${sopsFolder}/agents.yaml";
          };
          "tokens/huggingface" = {
            sopsFile = "${sopsFolder}/agents.yaml";
          };
        }
        // lib.optionalAttrs osConfig.hostSpec.isWork {
          # FIXME(secrets): Need an activation script to build a config.yml using
          # multiple files (ie: work and personal)
          "config/glab" = {
            sopsFile = "${sopsFolder}/development.yaml";
            path = "${homeDirectory}/.config/glab/config.yml";
          };
        }
        // yubikeySecrets
        // workSopsSecrets;
    };

    xdg.configFile."sops/age/fido2.txt" = lib.mkIf useFido2 { source = fido2Identities; };
    home.packages = lib.optional useFido2 pkgs.age-plugin-fido2-hmac;
    home.sessionVariables = lib.mkIf useFido2 { SOPS_AGE_KEY_FILE = fido2KeyFile; };
  };
}
