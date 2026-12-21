{
  pkgs,
  lib,
  stdenvNoCC,
  ...
}:
stdenvNoCC.mkDerivation (finalAttrs: rec {
  pname = "long-rsync";
  version = "0.0.1-unstable-2025-12-30";
  perHostLocks = false;
  dontUnpack = true;
  dontConfigure = true;
  dontBuild = true;

  # Set these via overrideAttrs. They're checked at runtime, not at eval
  # time, so nix flake check can still evaluate the bare package.
  recipients = [ "" ];
  deliverer = "";
  sshPort = "";

  installPhase =
    let
      script = pkgs.writeShellApplication {
        name = "long-rsync";
        runtimeInputs = lib.attrValues {
          inherit (pkgs)
            rsync
            openssh
            gnused
            coreutils
            msmtp
            ;
        };
        text =
          # bash
          ''
            export RECIPIENTS=''${RECIPIENTS:-${lib.concatStringsSep ", " finalAttrs.recipients}}
            export DELIVERER=''${DELIVERER:-${finalAttrs.deliverer}}
            export SSH_PORT=''${SSH_PORT:-${toString finalAttrs.sshPort}}
            if [ -z "$DELIVERER" ] || [ -z "''${RECIPIENTS//[ ,]/}" ]; then
              echo "long-rsync: set recipients/deliverer via overrideAttrs or RECIPIENTS/DELIVERER" >&2
              exit 1
            fi
            ${lib.readFile ./long-rsync.sh}
          '';
      };
    in
    ''
      runHook preInstall

      install -Dm755 ${lib.getExe script} $out/bin/${script.meta.mainProgram}

      runHook postInstall
    '';
})
