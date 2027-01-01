# Run timers to check if other systems on the LAN are still alive
{
  config,
  pkgs,
  lib,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.services.heartbeat-check;
  vpn = config.hostSpec.networking.subnets.o-lan.wg-subnet.hosts;
  targets =
    map (host: "${host}=${host}") cfg.hosts ++ map (host: "${host}=${vpn.${host}.ip}") cfg.vpnHosts;
  heartbeatScript = pkgs.writeScript "heartbeat.sh" ''
    #!/usr/bin/env bash
    set -euo pipefail
    STATE_DIR=/run/heartbeat
    mkdir -p $STATE_DIR || true

    function notify() {
      host=$1
      TMPDIR=$(mktemp -d)
      cat >"$TMPDIR"/heartbeat.txt <<-EOF
    From:box@${config.hostSpec.domain}
    Subject: [${config.networking.hostName}: heartbeat] $(date) $host Heartbeat Notice
      $2
    EOF
      ${lib.getBin pkgs.msmtp}/bin/msmtp -t admin@${config.hostSpec.domain} <"$TMPDIR"/heartbeat.txt
      rm -rf "$TMPDIR"
    }
    # <name>=<address to ping>
    hosts=(${lib.escapeShellArgs targets})
    #echo "Checking hosts: ''${hosts[@]}"
      for target in ''${hosts[@]}; do
        host=''${target%%=*}
        if ! ${lib.getBin pkgs.inetutils}/bin/ping -c ${lib.toString cfg.pingCount} -w ${
          lib.toString (cfg.pingCount + 1)
        } ''${target#*=} > /dev/null; then
          #echo "Host down: $host"
          if [ ! -f $STATE_DIR/$host ]; then
            # Only remember it once the mail is out, so a mail that can't be sent is tried again
            notify $host "$host is not responding to pings from ${config.networking.hostName}"
            echo "$(date)" > $STATE_DIR/$host
          fi
        else
          #echo "Host up: $host"
          #echo $?
          if [ -f $STATE_DIR/$host ]; then
            notify $host "$host started responding to pings from ${config.networking.hostName}"
            rm -f $STATE_DIR/$host || true
          fi
        fi
      done
    #echo "Finished checking hosts"
  '';
in
{
  options.${namespace}.services.heartbeat-check = {
    enable = lib.mkEnableOption "Run timers to check if other systems on the LAN are still alive";
    interval = lib.mkOption {
      type = lib.types.int;
      default = 5 * 60;
      description = "Interval in seconds between heartbeat checks";
    };
    hosts = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "List of hosts to check for heartbeat";
    };
    vpnHosts = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Names of hosts to check for heartbeat at their VPN address";
    };
    pingCount = lib.mkOption {
      type = lib.types.int;
      default = 5;
      description = "Number of pings to send to each host";
    };
  };
  config = lib.mkIf cfg.enable {
    systemd = {
      services."heartbeat-check" = {
        description = "Check if other systems on the LAN are still alive";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        serviceConfig = {
          ExecStart = "${pkgs.bash}/bin/bash ${heartbeatScript}";
          RemainAfterExit = false;
        };
      };
      timers."heartbeat-check" = {
        description = "Check if other systems on the LAN are still alive";
        wantedBy = [ "timers.target" ];
        after = [ "network-online.target" ];
        requires = [ "network-online.target" ];
        timerConfig = {
          OnBootSec = "1min";
          OnUnitInactiveSec = "${lib.toString cfg.interval}";
        };
      };
    };
  };
}
