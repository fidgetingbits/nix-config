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

  # Prints only the identities of the plugged-in YubiKeys (by serial, from
  # yubikey.identifiers), so sops doesn't ask for a PIN once per other key.
  # Falls back to every identity if none is recognised.
  sopsAgeIdentity =
    let
      serials =
        (osConfig.yubikey.identifiers or { })
        |> lib.mapAttrsToList (name: id: "[${lib.toString id}]=${lib.escapeShellArg name}")
        |> lib.concatStringsSep " ";
    in
    pkgs.writeShellApplication {
      name = "sops-age-identity";
      runtimeInputs = [
        pkgs.gawk
        pkgs.yubikey-manager
      ];
      text = ''
        file=${fido2KeyFile}
        declare -A names=(${serials})
        wanted=()
        for serial in $(ykman list --serials 2>/dev/null || true); do
          [ -n "''${names[$serial]:-}" ] && wanted+=("''${names[$serial]}")
        done
        if [ "''${#wanted[@]}" -gt 0 ]; then
          out=$(awk -v want=" ''${wanted[*]} " '
            /^# yubikey: / { name = $3 }
            /^AGE-PLUGIN-/ && index(want, " " name " ") { print }
          ' "$file")
          if [ -n "$out" ]; then
            echo "$out"
            exit 0
          fi
        fi
        cat "$file"
      '';
    };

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
    home.packages = lib.optionals useFido2 [
      pkgs.age-plugin-fido2-hmac
      sopsAgeIdentity
    ];
    home.sessionVariables = lib.mkIf useFido2 { SOPS_AGE_KEY_CMD = lib.getExe sopsAgeIdentity; };
    # The unit decrypts with age.keyFile. With this variable set, sops would also
    # run the command (a slow YubiKey scan) once per recipient of every file.
    systemd.user.services.sops-nix.Service.UnsetEnvironment = lib.mkIf useFido2 [ "SOPS_AGE_KEY_CMD" ];
  };
}
