# Collects logs in VictoriaLogs and pushes a notification when something connects or
# looks up a name for the first time. See docs/log-hub.md
{
  config,
  inputs,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.logHub;
  sopsFolder = lib.toString inputs.nix-secrets + "/sops";
  olan = config.hostSpec.networking.subnets.o-lan;
  ntfyPort = 2586;

  watcherConfig = (pkgs.formats.json { }).generate "log-watch.json" {
    logsUrl = "http://127.0.0.1:${toString cfg.port}";
    ntfyUrl = "http://127.0.0.1:${toString ntfyPort}/${cfg.topic}";
    inherit (cfg) learnDays silentMinutes;
    # IP -> name
    clients = lib.listToAttrs (
      map (name: lib.nameValuePair olan.hosts.${name}.ip name) cfg.watchedClients
    );
    publicSuffixList = "${pkgs.publicsuffix-list}/share/publicsuffix/public_suffix_list.dat";
  };
in
{
  options.${namespace}.logHub = {
    enable = lib.mkEnableOption "the log hub";
    port = lib.mkOption {
      type = lib.types.port;
      default = 9428;
      description = "Local port of VictoriaLogs, which serves its UI and takes journal uploads";
    };
    syslogPort = lib.mkOption {
      type = lib.types.port;
      default = 5140;
      description = "UDP port the o-lan gateway sends syslog to";
    };
    retention = lib.mkOption {
      type = lib.types.str;
      default = "90d";
      description = "How long logs are kept";
    };
    maxDiskSpace = lib.mkOption {
      type = lib.types.str;
      default = "30GB";
      description = "Oldest logs are dropped early once they take up more than this";
    };
    topic = lib.mkOption {
      type = lib.types.str;
      default = "hosts";
      description = "ntfy topic for notifications";
    };
    watchedClients = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "oath" ];
      description = ''
        o-lan hosts to notify about when the gateway's logs show them looking up a new
        domain or connecting to a new address. Everything else the gateway sends is
        only stored.
      '';
    };
    learnDays = lib.mkOption {
      type = lib.types.int;
      default = 14;
      description = "Days to record what's normal for a new host before notifying about it";
    };
    silentMinutes = lib.mkOption {
      type = lib.types.int;
      default = 90;
      description = "Notify when a host that used to send logs has sent none for this long";
    };
  };

  config = lib.mkIf cfg.enable {
    services.victorialogs = {
      enable = true;
      # Reached over an ssh tunnel, since it has no login
      listenAddress = "127.0.0.1:${toString cfg.port}";
      extraOptions = [
        "-retentionPeriod=${cfg.retention}"
        "-retention.maxDiskSpaceUsageBytes=${cfg.maxDiskSpace}"
        "-syslog.listenAddr.udp=:${toString cfg.syslogPort}"
        "-journald.streamFields=_HOSTNAME,_SYSTEMD_UNIT"
      ];
    };

    networking.firewall.extraInputRules = ''
      ip saddr ${olan.gateway} udp dport ${toString cfg.syslogPort} accept comment "Gateway syslog"
    '';

    services.ntfy-sh = {
      enable = true;
      environmentFile = config.sops.templates."ntfy.env".path;
      settings = {
        base-url = "https://ntfy.${config.hostSpec.hostName}.${config.hostSpec.domain}";
        listen-http = "127.0.0.1:${toString ntfyPort}";
        behind-proxy = true;
        auth-default-access = "deny-all";
        auth-access = [ "*:${cfg.topic}:write-only" ];
      };
    };

    sops = {
      # <user>:<bcrypt hash>:admin, from `ntfy user hash`
      secrets."ntfy/auth-users".sopsFile = "${sopsFolder}/${config.hostSpec.hostName}.yaml";
      templates."ntfy.env" = {
        content = "NTFY_AUTH_USERS=${config.sops.placeholder."ntfy/auth-users"}";
        restartUnits = [ "ntfy-sh.service" ];
      };
    };

    systemd.services.log-watch = {
      description = "Notify about new connections and lookups";
      after = [
        "victorialogs.service"
        "ntfy-sh.service"
      ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${lib.getExe pkgs.python3} ${./log-watch.py} ${watcherConfig}";
        DynamicUser = true;
        StateDirectory = "log-watch";
        IPAddressAllow = "localhost";
        IPAddressDeny = "any";
        ProtectHome = true;
      };
    };
    systemd.timers.log-watch = {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "5min";
        OnUnitInactiveSec = "5min";
      };
    };

    environment = lib.optionalAttrs config.introdus.impermanence.enable {
      persistence.${config.hostSpec.persistFolder}.directories =
        map
          (name: {
            directory = "/var/lib/private/${name}";
            user = "nobody";
            group = "nogroup";
          })
          [
            "log-watch"
            "ntfy-sh"
            "victorialogs"
          ];
    };

    ${namespace}.services = {
      nginx.enable = true;
      nginxProxy.services = [
        {
          subDomain = "ntfy";
          port = ntfyPort;
          ssl = false;
          extraLocationSettings.proxyWebsockets = true;
        }
      ];
    };
  };
}
