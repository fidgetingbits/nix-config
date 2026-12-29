# Ask for whichever LUKS secret can actually be used at boot.
#
# systemd-cryptsetup asks for the PIN of an enrolled FIDO2 key before it looks
# for the key. This picks the prompt instead:
#
# - No key plugged in: passphrase. A oneshot in the initrd gives a plugged-in
#   key a few seconds to show up before deciding.
# - Key plugged in while the passphrase prompt is up: back to the PIN.
# - Someone logs in over initrd SSH: passphrase, for the rest of the boot, since
#   a key can't be touched from there.
#
# The passphrase prompt comes from turning off LUKS token support, and a prompt
# is switched by restarting the cryptsetup units that are still waiting.
#
# Turning off token support skips any other token found through the LUKS header,
# so a TPM needs "tpm2-device=auto" in
# boot.initrd.luks.devices.<name>.crypttabExtraOpts.
{
  config,
  lib,
  pkgs,
  utils,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.luksAbsentKey;
  service = "luks-absent-key";
  pluggedService = "luks-key-plugged";
  envFile = "/run/${service}.env";
  remoteFlag = "/run/${service}.remote";
  noTokens = "SYSTEMD_CRYPTSETUP_USE_TOKEN_MODULE=0";

  cryptsetupUnits =
    config.boot.initrd.luks.devices
    |> lib.attrNames
    |> map (name: "systemd-cryptsetup@${utils.escapeSystemdPath name}");

  # Only units still waiting for a secret: restarting a finished one would lock
  # the volume again
  restartPrompts = ''
    for unit in ${lib.escapeShellArgs (map (unit: "${unit}.service") cryptsetupUnits)}; do
      if [ "$(systemctl show --property=ActiveState --value "$unit")" = activating ]; then
        systemctl restart --no-block "$unit"
      fi
    done
  '';
in
{
  options.${namespace}.luksAbsentKey = {
    enable =
      lib.mkEnableOption "skipping the FIDO2 PIN prompt at LUKS unlock when no key can be used"
      // {
        default = config.hostSpec.useYubikey && config.boot.initrd.luks.devices != { };
        defaultText = lib.literalMD "on hosts with a YubiKey and LUKS";
      };
    waitSecs = lib.mkOption {
      type = lib.types.ints.positive;
      default = 3;
      description = "How long a plugged-in key gets to be detected. Without a key, the passphrase prompt can be delayed by this long.";
    };
  };

  config = lib.mkIf cfg.enable {
    boot.initrd = {
      services.udev.rules = ''
        SUBSYSTEM=="hidraw", ENV{ID_FIDO_TOKEN}=="1", TAG+="systemd", ENV{SYSTEMD_WANTS}+="${pluggedService}.service"
      '';

      systemd.services = {
        ${service} = {
          description = "Check for a FIDO2 key before LUKS unlock";
          unitConfig.DefaultDependencies = false;
          wants = [ "systemd-udevd.service" ];
          after = [
            "systemd-udevd.service"
            "systemd-udev-trigger.service"
          ];
          before = map (unit: "${unit}.service") cryptsetupUnits;
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          script = ''
            for _ in $(seq ${toString (cfg.waitSecs * 5)}); do
              key=$(udevadm trigger --dry-run --verbose --subsystem-match=hidraw --property-match=ID_FIDO_TOKEN=1)
              if [ -n "$key" ]; then
                echo "FIDO2 key found: $key"
                exit 0
              fi
              sleep 0.2
            done
            echo "No FIDO2 key found, asking for the passphrase"
            echo ${noTokens} >${envFile}
          '';
        };

        # Started by the udev rule
        ${pluggedService} = {
          description = "Switch LUKS unlock to the FIDO2 key";
          unitConfig.DefaultDependencies = false;
          after = [ "${service}.service" ];
          serviceConfig.Type = "oneshot";
          script = ''
            if [ ! -e ${envFile} ] || [ -e ${remoteFlag} ]; then
              exit 0
            fi
            rm ${envFile}
            ${restartPrompts}
          '';
        };
      }
      // lib.genAttrs cryptsetupUnits (_: {
        overrideStrategy = "asDropin";
        wants = [ "${service}.service" ];
        after = [ "${service}.service" ];
        serviceConfig.EnvironmentFile = "-${envFile}";
      });

      # sshd runs this for every login, before the user's shell
      systemd.contents = lib.mkIf config.boot.initrd.network.ssh.enable {
        "/etc/ssh/sshrc".source = pkgs.writeText "initrd-sshrc" ''
          PATH=/bin
          : >${remoteFlag}
          if [ ! -e ${envFile} ]; then
            echo ${noTokens} >${envFile}
            ${restartPrompts}
            # The password agent quits if there is no prompt yet
            for _ in $(seq 50); do
              for ask in /run/systemd/ask-password/ask.*; do
                case $(cat "$ask" 2>/dev/null) in
                  *Message=*PIN*) ;;
                  *Message=*) break 2 ;;
                esac
              done
              sleep 0.1
            done
          fi
        '';
      };
    };
  };
}
