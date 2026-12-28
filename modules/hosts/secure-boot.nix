# Secure Boot with this host's own keys, via lanzaboote.
#
# The keys live in pkiBundle and are created before this is enabled
# (`just secure-boot-keys HOST`, which also backs them up to sops). Enrolling
# them in the firmware is a separate step (`just secure-boot-enroll HOST`), so
# sbctl can check the TPM event log for option ROMs that need Microsoft's keys
# before anything is written. See docs/secure-boot.md.
{
  config,
  lib,
  pkgs,
  inputs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.secureBoot;
in
{
  imports = [ "${inputs.lanzaboote}/nix/modules/lanzaboote.nix" ];

  options.${namespace}.secureBoot = {
    enable = lib.mkEnableOption "Secure Boot with lanzaboote and this host's own keys";
    pkiBundle = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/sbctl";
      description = "Where sbctl keeps the Secure Boot keys";
    };
  };

  config = lib.mkIf cfg.enable {
    boot.loader.systemd-boot.enable = lib.mkForce false;
    boot.lanzaboote = {
      enable = true;
      # Not in 26.11 yet. Plain upstream unstable (no local nixpkgs config or
      # overlays, even under --impure), so it comes from the binary cache
      package =
        (import inputs.nixpkgs-unstable-upstream {
          inherit (pkgs.stdenv.hostPlatform) system;
          config = { };
          overlays = [ ];
        }).lanzaboote-tool;
      inherit (cfg) pkiBundle;
    };

    environment.systemPackages = [ pkgs.sbctl ];

    environment.persistence = lib.mkIf config.introdus.impermanence.enable {
      ${config.hostSpec.persistFolder}.directories = [
        {
          directory = cfg.pkiBundle;
          mode = "0700";
        }
      ];
    };
  };
}
