# Initrd files sealed by this host's TPM, for hosts booted by lanzaboote.
#
# boot.initrd.secrets are appended to the initrd on the ESP in plain text. For
# the files listed here, a service on the running system instead seals each
# source with systemd-creds to the TPM and to the given PCRs (by default PCR 7:
# whether Secure Boot is on, and with which keys) and writes the result to
# <ESP>/loader/credentials/<name>.cred. The boot stub passes those files to the
# initrd, and initrd-tpm-credentials decrypts each one to its target before
# the units that need it start. The TPM only opens them on this machine, booted
# with the same Secure Boot state and keys.
#
# Changing the firmware's key databases (enrolling keys, a dbx update) changes
# PCR 7. The next boot can't open the credentials and goes on without them;
# once it is up, the running system seals them again for the new value.
{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.initrdTpmCredentials;
  enabled = cfg.files != { };
  credDir = "${config.boot.loader.efi.efiSysMountPoint}/loader/credentials";
  pcrs = lib.concatMapStringsSep "+" toString cfg.pcrs;

  # Where systemd puts credentials it got from the boot stub, before and after
  # importing them
  initrdCred = name: [
    "/run/credentials/@encrypted/${name}"
    "/.extra/global_credentials/${name}.cred"
  ];

  seal = pkgs.writeShellApplication {
    name = "initrd-tpm-seal";
    runtimeInputs = [
      config.systemd.package
      pkgs.coreutils
      pkgs.diffutils
    ];
    text = ''
      status=0
      install -d -m 0700 ${credDir}
      ${lib.concatMapAttrsStringSep "\n" (name: f: ''
        src=${lib.escapeShellArg f.source}
        out=${credDir}/${name}.cred
        if [ ! -s "$src" ]; then
          echo "${name}: $src is missing, not sealing it" >&2
          status=1
        elif [ -e "$out" ] && systemd-creds decrypt --name=${name} "$out" - 2>/dev/null | cmp -s - "$src"; then
          echo "${name}: sealed credential is current"
        else
          systemd-creds encrypt --with-key=tpm2 --tpm2-pcrs=${pcrs} --name=${name} "$src" "$out.new"
          # Only keep a credential that this TPM opens to the same content
          if systemd-creds decrypt --name=${name} "$out.new" - | cmp -s - "$src"; then
            mv "$out.new" "$out"
            echo "${name}: sealed to PCR ${pcrs}"
          else
            rm -f "$out.new"
            echo "${name}: sealed credential does not round-trip, not keeping it" >&2
            status=1
          fi
        fi
      '') cfg.files}
      sync -f ${credDir}
      exit "$status"
    '';
  };

  unseal = pkgs.writeShellScript "initrd-tpm-unseal" ''
    status=0
    ${lib.concatMapAttrsStringSep "\n" (name: f: ''
      found=
      for c in ${lib.escapeShellArgs (initrdCred name)}; do
        if [ -e "$c" ]; then
          found=$c
          break
        fi
      done
      if [ -z "$found" ]; then
        echo "${name}: no credential from the boot stub" >&2
        status=1
      else
        mkdir -p "$(dirname ${f.target})"
        umask 077
        if systemd-creds decrypt --name=${name} "$found" ${f.target}.new; then
          chmod ${f.mode} ${f.target}.new
          mv ${f.target}.new ${f.target}
        else
          rm -f ${f.target}.new
          echo "${name}: the TPM did not open the credential" >&2
          status=1
        fi
      fi
    '') cfg.files}
    exit "$status"
  '';
in
{
  options.${namespace}.initrdTpmCredentials = {
    files = lib.mkOption {
      default = { };
      description = "Files to seal with the TPM and decrypt in the initrd, by credential name";
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            source = lib.mkOption {
              type = lib.types.str;
              description = "File on the running system to seal, such as a sops secret path";
            };
            target = lib.mkOption {
              type = lib.types.str;
              description = "Where the initrd puts the decrypted file";
            };
            mode = lib.mkOption {
              type = lib.types.str;
              default = "0600";
              description = "Mode of the decrypted file";
            };
          };
        }
      );
    };
    pcrs = lib.mkOption {
      type = lib.types.listOf (lib.types.ints.between 0 23);
      default = [ 7 ];
      description = "PCRs the credentials are bound to";
    };
    neededBy = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "sshd.service" ];
      description = "Initrd units that start after the files are decrypted";
    };
  };

  config = lib.mkIf enabled {
    assertions = [
      {
        assertion = config.boot.lanzaboote.enable;
        message = "${namespace}.initrdTpmCredentials needs lanzaboote";
      }
    ];

    security.tpm2.enable = true;

    systemd.services.initrd-tpm-seal = {
      description = "Seal initrd credentials with the TPM";
      # Also run on every switch, after activation has put new secrets in place
      wantedBy = [
        "multi-user.target"
        "sysinit-reactivation.target"
      ];
      partOf = [ "sysinit-reactivation.target" ];
      after = [
        "local-fs.target"
        "tpm2.target"
      ];
      unitConfig = {
        ConditionPathExists = "/dev/tpmrm0";
        RequiresMountsFor = config.boot.loader.efi.efiSysMountPoint;
      };
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = lib.getExe seal;
      };
    };

    boot.initrd.systemd = {
      tpm2.enable = true;
      storePaths = [ unseal ];
      extraBin.systemd-creds = "${config.boot.initrd.systemd.package}/bin/systemd-creds";
      services.initrd-tpm-credentials = {
        description = "Decrypt TPM-sealed initrd credentials";
        unitConfig.DefaultDependencies = false;
        wantedBy = [ "initrd.target" ] ++ cfg.neededBy;
        before = cfg.neededBy;
        after = [ "tpm2.target" ];
        wants = [ "tpm2.target" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = unseal;
        };
      };
    };
  };
}
