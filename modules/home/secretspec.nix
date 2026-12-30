# secretspec, with a "personal" provider alias that every project's
# secretspec.toml can use. The alias reads a sops file in the nix-secrets
# checkout that only YubiKeys can decrypt, so tokens are decrypted when a
# command asks for them (with a touch) instead of at login. Its keys are
# top-level, because secretspec refs only reach top-level keys:
#
#   [profiles.default]
#   GITLAB_TOKEN = { description = "...", ref = { item = "gitlab_work" }, providers = ["personal"] }
{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.secretspec;
  toml = pkgs.formats.toml { };
in
{
  options.${namespace}.secretspec = {
    enable = lib.mkEnableOption "secretspec with a personal sops provider";
    sopsFile = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/dev/nix/config/nix-secrets/sops/personal-tokens.yaml";
      description = "sops file behind the personal provider (a checkout, not the store copy, so secretspec set can write it)";
    };
  };

  config = lib.mkIf cfg.enable {
    # The sops provider and global provider aliases need 0.17 or newer
    home.packages = [ pkgs.unstable.secretspec ];

    xdg.configFile."secretspec/config.toml".source = toml.generate "secretspec-config.toml" {
      defaults.providers.personal = "sops://${cfg.sopsFile}?age_key_cmd=sops-age-identity";
      audit = {
        enabled = true;
        path = "${config.xdg.stateHome}/secretspec/audit.log";
      };
    };
  };
}
