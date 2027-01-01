# Sends an email with the last log lines when a systemd service fails. Covers every
# service that a timer starts, and on servers every other service as well.
{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.services.failure-mail;
  inherit (config.hostSpec) hostName;

  timerServices =
    config.systemd.timers
    |> lib.filterAttrs (_: timer: timer.enable)
    |> lib.mapAttrsToList (name: timer: lib.removeSuffix ".service" (timer.timerConfig.Unit or name));

  isCovered =
    name:
    !lib.hasPrefix "failure-mail" name
    && !lib.elem name cfg.ignore
    && (cfg.allServices || lib.elem name timerServices);

  stateDir = "/run/failure-mail";

  # Started by the failed unit. Only takes note of it, so that many units failing at once
  # end up in one mail.
  record = pkgs.writeShellApplication {
    name = "failure-mail-record";
    runtimeInputs = lib.attrValues { inherit (pkgs) coreutils findutils; };
    text = ''
      unit=$1
      if [ -n "$(find "${stateDir}/sent/$unit" -mmin -${
        toString (cfg.repeatHours * 60)
      } 2>/dev/null)" ]; then
        echo "Already sent a mail about $unit in the last ${toString cfg.repeatHours} hours"
        exit 0
      fi
      # systemd also starts us when something the unit needs failed, so that it never ran.
      # The unit's own result is still "success" in that case.
      echo "''${MONITOR_SERVICE_RESULT:-success}" >"${stateDir}/pending/$unit"
    '';
  };

  send = pkgs.writeShellApplication {
    name = "failure-mail-send";
    runtimeInputs = lib.attrValues { inherit (pkgs) coreutils msmtp systemd; };
    text = ''
      cd ${stateDir}/pending
      shopt -s nullglob

      # Give services that restart themselves a moment to come back
      sleep ${toString cfg.graceSeconds}
      while true; do
        failed=()
        for unit in *; do
          case "$(systemctl show -P ActiveState "$unit")/$(systemctl show -P SubState "$unit")" in
            failed/* | activating/auto-restart*) failed+=("$unit") ;;
            activating/*) ;; # Running again, wait for how it ends
            *)
              if [ "$(cat "$unit")" = success ]; then
                failed+=("$unit")
              else
                echo "$unit recovered, not sending a mail"
                rm "$unit"
              fi
              ;;
          esac
        done

        if [ "''${#failed[@]}" -gt 0 ]; then
          body=$(
            for unit in "''${failed[@]}"; do
              echo "=== $unit ==="
              systemctl status --lines=0 --no-pager --full "$unit" || true
              echo
              journalctl --unit "$unit" --lines=${toString cfg.logLines} --no-pager --output=short-iso || true
              echo
            done
          )
          subject=''${failed[0]}
          if [ "''${#failed[@]}" -gt 1 ]; then
            subject+=" and $((''${#failed[@]} - 1)) more"
          fi
          if msmtp -t <<EOF
      To: ${lib.concatStringsSep ", " cfg.to}
      From: ${cfg.from}
      Subject: [${hostName}: failed] $subject

      Failed on ${hostName}: ''${failed[*]}
      No more mails about the same service for ${toString cfg.repeatHours} hours.

      $body
      EOF
          then
            mv -- "''${failed[@]}" ${stateDir}/sent/
            touch -- "''${failed[@]/#/${stateDir}/sent/}"
          else
            echo "Couldn't send the mail, trying again in 10 minutes"
          fi
        fi

        left=(*)
        [ "''${#left[@]}" -gt 0 ] || exit 0
        sleep 600
      done
    '';
  };
in
{
  options = {
    ${namespace}.services.failure-mail = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = config.introdus.mail-delivery.enable;
        defaultText = lib.literalExpression "config.introdus.mail-delivery.enable";
        description = "Send an email when a systemd service fails";
      };
      allServices = lib.mkOption {
        type = lib.types.bool;
        default = config.hostSpec.isServer;
        defaultText = lib.literalExpression "config.hostSpec.isServer";
        description = "Cover every service instead of only the ones that a timer starts";
      };
      ignore = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "fwupd-refresh" ];
        description = "Services to never send a mail about, without the .service suffix";
      };
      to = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = config.hostSpec.email.${hostName}.alerts or [ config.hostSpec.email.admin ];
        defaultText = lib.literalExpression "the host's alerts addresses, else the admin's";
        description = "List of emails to send notifications to";
      };
      from = lib.mkOption {
        type = lib.types.str;
        default = config.hostSpec.email.notifier;
        description = "Email address to send notifications from";
      };
      repeatHours = lib.mkOption {
        type = lib.types.int;
        # Less than a day, so a daily job that keeps failing sends a mail every day
        default = 20;
        description = "Hours to stay quiet about a service after sending a mail about it";
      };
      graceSeconds = lib.mkOption {
        type = lib.types.int;
        default = 60;
        description = "How long a service has to recover by itself before a mail is sent";
      };
      logLines = lib.mkOption {
        type = lib.types.int;
        default = 50;
        description = "How many of the service's log lines to include";
      };
    };

    systemd.services = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule (
          { name, ... }:
          {
            config.onFailure = lib.mkIf (cfg.enable && isCovered name) [ "failure-mail@%n.service" ];
          }
        )
      );
    };
  };

  config = lib.mkIf cfg.enable {
    ${namespace}.services.failure-mail.ignore = [
      "fwupd-refresh" # Fails whenever the update server can't be reached
      "update-locatedb"
    ];

    systemd = {
      services = {
        "failure-mail@" = {
          description = "Take note of the failure of %i";
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${lib.getExe record} %i";
          };
        };
        failure-mail = {
          description = "Send an email about failed services";
          # A rebuild shouldn't interrupt a mail that is waiting for the network
          restartIfChanged = false;
          serviceConfig.ExecStart = lib.getExe send;
        };
        # Comes from a package, so it only gets the setting when it's mentioned here
        fstrim = lib.mkIf config.services.fstrim.enable { };
      };
      paths.failure-mail = {
        description = "Watch for failed services to send an email about";
        wantedBy = [ "multi-user.target" ];
        pathConfig.DirectoryNotEmpty = "${stateDir}/pending";
      };
      tmpfiles.rules = [
        "d ${stateDir} 0700 root root -"
        "d ${stateDir}/pending 0700 root root -"
        "d ${stateDir}/sent 0700 root root -"
      ];
    };
  };
}
