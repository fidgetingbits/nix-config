# Watchdogs that restart rosenpass when it gets stuck, for every peer that this host
# connects to. The side that gets connected to can't fix the link, so it has nothing to do.
{
  config,
  lib,
  namespace,
  pkgs,
  ...
}:
let
  cfg = config.${namespace}.wireguard;

  outgoingPeers = lib.filter (peer: peer.endpoint != null) config.services.rosenpass.settings.peers;
  endpointHosts = lib.unique (map (peer: lib.head (lib.splitString ":" peer.endpoint)) outgoingPeers);
  peerNames = lib.listToAttrs (
    map (host: lib.nameValuePair host.wireguardPubKey host.name) (
      cfg.peers ++ map (peer: peer.host) cfg.directPeers
    )
  );

  # Lives in rosenpass's RuntimeDirectory, so systemd removes it whenever rosenpass stops
  resolvedFile = "/run/rosenpass/resolved-endpoints";

  # Prints "<host> <address>" for every address of every endpoint
  resolveEndpoints = pkgs.writeShellApplication {
    name = "rosenpass-resolve-endpoints";
    runtimeInputs = lib.attrValues { inherit (pkgs) coreutils gawk getent; };
    text = ''
      # Most hosts only have one endpoint
      # shellcheck disable=SC2043
      for host in ${lib.escapeShellArgs endpointHosts}; do
        # Fails when offline, which just leaves the host out
        { getent ahosts "$host" || true; } | awk -v host="$host" '{ print host, $1 }'
      done | sort -u
    '';
  };

  dnsWatchdog = pkgs.writeShellApplication {
    name = "rosenpass-dns-watchdog";
    runtimeInputs = lib.attrValues {
      inherit (pkgs) coreutils systemd;
      inherit resolveEndpoints;
    };
    text = ''
      # Not running, or in between restarts. It looks up the endpoints when it starts.
      [ -f ${resolvedFile} ] || exit 0

      # Rosenpass tries every address it found, so only new ones matter
      new=$(comm -13 ${resolvedFile} <(rosenpass-resolve-endpoints))
      if [ -n "$new" ]; then
        echo "Endpoint address changed since rosenpass started, restarting it:"
        echo "$new"
        systemctl restart rosenpass.service
      fi
    '';
  };

  pskWatchdog = pkgs.writeShellApplication {
    name = "rosenpass-psk-watchdog";
    runtimeInputs = lib.attrValues {
      inherit (pkgs)
        coreutils
        gawk
        systemd
        wireguard-tools
        ;
    };
    text = ''
      # Rosenpass normally exchanges a key within seconds of starting. Wait this long after a
      # start before restarting it again, so an unreachable peer doesn't cause a restart every
      # time this runs.
      MISSING_GRACE=120
      # A working link does a handshake at least every 3 minutes
      STALE_HANDSHAKE=300

      # wireguard-${cfg.interface}-watchdog deals with this
      systemctl is-active --quiet wireguard-${cfg.interface}.service || exit 0

      now=$(date +%s)
      case "$(systemctl show -P ActiveState rosenpass.service)" in
        active)
          started=$(systemctl show -P ActiveEnterTimestamp --timestamp=unix rosenpass.service)
          uptime=$((now - ''${started#@}))
          ;;
        # Rosenpass stays stopped if ${cfg.interface} failed to come up when it was meant to start
        inactive | failed) uptime=$now ;;
        # Already on its way up, or restarting by itself
        *) exit 0 ;;
      esac

      field() {
        wg show ${cfg.interface} "$1" | awk -v key="$2" '$1 == key { print $2 }'
      }

      check_peer() {
        local name=$1 key=$2 psk handshake
        psk=$(field preshared-keys "$key")
        if [ -z "$psk" ] || [ "$psk" = "(none)" ]; then
          if [ "$uptime" -ge "$MISSING_GRACE" ]; then
            echo "$name: no pre-shared key"
            return 1
          fi
          return 0
        fi

        # When rosenpass loses a peer it replaces the key with a random one, so a key being
        # set doesn't mean that it works. No handshake can succeed with a random key.
        handshake=$(field latest-handshakes "$key")
        if [ $((now - handshake)) -ge "$STALE_HANDSHAKE" ] && [ "$uptime" -ge "$STALE_HANDSHAKE" ]; then
          echo "$name: has a pre-shared key, but no handshake in the last $STALE_HANDSHAKE seconds"
          return 1
        fi
      }

      stuck=0
      ${lib.concatMapStringsSep "\n" (
        peer:
        "check_peer ${
          lib.escapeShellArgs [
            (peerNames.${peer.peer} or peer.peer)
            peer.peer
          ]
        } || stuck=1"
      ) outgoingPeers}

      if [ "$stuck" = 1 ]; then
        echo "Restarting rosenpass"
        systemctl restart rosenpass.service
      fi
    '';
  };

  mkWatchdog = description: script: {
    services.${script.name} = {
      inherit description;
      serviceConfig = {
        Type = "oneshot";
        ExecStart = lib.getExe script;
      };
    };
    timers.${script.name} = {
      inherit description;
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "2min";
        OnUnitActiveSec = "1min";
      };
    };
  };
in
lib.mkIf (cfg.enable && outgoingPeers != [ ]) {
  systemd = lib.mkMerge [
    # Unlike WireGuard with dynamicEndpointRefreshSeconds, rosenpass only looks up its
    # endpoints when it starts. It misses an endpoint's IP changing, and names that resolve
    # differently at home and away.
    (mkWatchdog "Restart rosenpass when an endpoint's DNS record changes" dnsWatchdog)
    {
      # Runs right before rosenpass does its own lookup
      services.rosenpass.preStart = "${lib.getExe resolveEndpoints} > ${resolvedFile}";
    }

    # Covers the rest:
    # - The WireGuard peer unit removes the peer, and its key, when a DNS lookup fails.
    #   Rosenpass doesn't notice until its next exchange.
    # - Rosenpass stays stopped when the interface fails to start, even after it recovers.
    (mkWatchdog "Restart rosenpass when a peer has no working pre-shared key" pskWatchdog)
  ];
}
