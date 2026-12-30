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
# reaches that command. When the caller already sets all of a tool's
# variables (`GH_TOKEN=... gh ...`), the wrapper runs the command directly:
#
#   secretspec.tools.gh = { package = pkgs.gh; env.GH_TOKEN = "github"; };
#
# More sops files can be added as providers, e.g. one for work tokens, and a
# tool picks one with `provider`. `command` lets two wrappers run the same
# program with different tokens (glab vs glab-work).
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
        providers = [ tool.provider ];
      }) tool.env;
    };

  wrapper =
    name: tool:
    lib.hiPrio (
      pkgs.writeShellScriptBin name ''
        # Variables already set by the caller (e.g. a temporary token) win
        if ${lib.concatMapStringsSep " && " (v: "[ -n \"\${${v}:-}\" ]") (lib.attrNames tool.env)}; then
          exec ${lib.getExe' tool.package tool.command} "$@"
        fi
        exec ${lib.getExe secretspec} run -f ${manifest name tool} -- ${lib.getExe' tool.package tool.command} "$@"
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
    extraProviders = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      example = lib.literalExpression ''{ work = "''${config.home.homeDirectory}/dev/nix/config/nix-secrets/sops/work-tokens.yaml"; }'';
      description = "More sops-backed provider aliases, by name, next to personal";
    };
    tools = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule (
          { name, ... }:
          {
            options = {
              command = lib.mkOption {
                type = lib.types.str;
                default = name;
                description = "Program in the package to run";
              };
              provider = lib.mkOption {
                type = lib.types.str;
                default = "personal";
                description = "Provider alias the values come from";
              };
              package = lib.mkOption {
                type = lib.types.package;
                description = "Package that provides the command";
              };
              env = lib.mkOption {
                type = lib.types.attrsOf lib.types.str;
                description = "Environment variable to set, mapped to its top-level key in the sops file";
              };
            };
          }
        )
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
        defaults.providers = lib.mapAttrs (_: file: "sops://${file}?age_key_cmd=sops-age-identity") (
          { personal = cfg.sopsFile; } // cfg.extraProviders
        );
        audit = {
          enabled = true;
          path = "${config.xdg.stateHome}/secretspec/audit.log";
        };
      };
    };

    home.packages = lib.mapAttrsToList wrapper cfg.tools;
  };
}
