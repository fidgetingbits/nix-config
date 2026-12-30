# secretspec, with a "personal" provider alias that every project's
# secretspec.toml can use. The alias reads a sops file in the nix-secrets
# checkout that only YubiKeys can decrypt, so tokens are decrypted when a
# command asks for them (with a touch) instead of at login. Its keys are
# top-level, because secretspec refs only reach top-level keys:
#
#   [profiles.default]
#   GITLAB_TOKEN = { description = "...", ref = { item = "gitlab_work" }, providers = ["personal"] }
#
# `tools` wraps commands that are run outside any project, so the token only
# reaches that command:
#
#   secretspec.tools.gh = { package = pkgs.gh; env.GH_TOKEN = "github"; };
{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.secretspec;
  secretspec = config.programs.secretspec.package;
  toml = pkgs.formats.toml { };

  manifest =
    name: tool:
    toml.generate "secretspec-${name}.toml" {
      project = {
        name = "tool-${name}";
        revision = "1.0";
      };
      profiles.default = lib.mapAttrs (var: item: {
        description = "${var} for ${name}";
        ref = { inherit item; };
        providers = [ "personal" ];
      }) tool.env;
    };

  wrapper =
    name: tool:
    lib.hiPrio (
      pkgs.writeShellScriptBin name ''
        exec ${lib.getExe secretspec} run -f ${manifest name tool} -- ${lib.getExe' tool.package name} "$@"
      ''
    );
in
{
  options.${namespace}.secretspec = {
    enable = lib.mkEnableOption "secretspec with a personal sops provider";
    sopsFile = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/dev/nix/config/nix-secrets/sops/personal-tokens.yaml";
      description = "sops file behind the personal provider (a checkout, not the store copy, so secretspec set can write it)";
    };
    tools = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            package = lib.mkOption {
              type = lib.types.package;
              description = "Package with the command of the same name";
            };
            env = lib.mkOption {
              type = lib.types.attrsOf lib.types.str;
              description = "Environment variable to set, mapped to its top-level key in the sops file";
            };
          };
        }
      );
      default = { };
      description = "Commands that always run through secretspec, from any directory";
    };
  };

  config = lib.mkIf cfg.enable {
    programs.secretspec = {
      enable = true;
      # The sops provider and global provider aliases need 0.17 or newer
      # devenv also ships a bin/secretspec; this one wins
      package = lib.mkDefault (lib.hiPrio pkgs.unstable.secretspec);
      settings = {
        defaults.providers.personal = "sops://${cfg.sopsFile}?age_key_cmd=sops-age-identity";
        audit = {
          enabled = true;
          path = "${config.xdg.stateHome}/secretspec/audit.log";
        };
      };
    };

    home.packages = lib.mapAttrsToList wrapper cfg.tools;
  };
}
