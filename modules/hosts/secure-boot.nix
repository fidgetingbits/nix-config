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

  # Writes a generation as one signed UKI (kernel, initrd and command line in a
  # single file) to the ESP. lanzaboote only removes files named nixos-* there,
  # so the entry stays in systemd-boot's menu after the generation is gone. The
  # initrd is the one from the store, without the secrets lanzaboote appends,
  # so a host booting it is unlocked at the keyboard.
  pinBootEntry = pkgs.writeShellApplication {
    name = "pin-boot-entry";
    runtimeInputs = [
      pkgs.systemdUkify
      pkgs.sbctl
      pkgs.coreutils
    ];
    text = ''
      gen=''${1:?usage: pin-boot-entry GENERATION}
      link=/nix/var/nix/profiles/system-$gen-link
      sys=$(readlink -f "$link")
      out=${config.boot.loader.efi.efiSysMountPoint}/EFI/Linux/pinned-stable.efi
      tmp=$(mktemp -d)
      trap 'rm -rf "$tmp"' EXIT

      # ID is the sort key: entries sort by it, so "pinned" comes after
      # lanzaboote's generations
      built=$(date -r "$link" +%F)
      cat >"$tmp/os-release" <<EOF
      ID=pinned
      PRETTY_NAME="PINNED: Generation $gen NixOS $(cat "$sys/nixos-version"), built on $built"
      VERSION_ID=$gen
      EOF

      ukify build \
        --linux="$sys/kernel" \
        --initrd="$sys/initrd" \
        --cmdline="init=$sys/init $(cat "$sys/kernel-params")" \
        --os-release="@$tmp/os-release" \
        --output="$tmp/pinned.efi"
      install -m 0644 "$tmp/pinned.efi" "$out"
      sbctl sign -s "$out"
    '';
  };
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
      # The bootloader is installed before activation sets up the
      # impermanence bind mount, so read the keys from where they persist
      pkiBundle =
        if config.introdus.impermanence.enable then
          "${config.hostSpec.persistFolder}${cfg.pkiBundle}"
        else
          cfg.pkiBundle;
    };

    environment.systemPackages = [
      pkgs.sbctl
      pinBootEntry
    ];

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
