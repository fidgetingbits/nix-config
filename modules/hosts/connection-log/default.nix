# Logs which unit connects where, and ships the journal to a log hub (../log-hub)
{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.connectionLog;
in
{
  options.${namespace}.connectionLog = {
    enable = lib.mkEnableOption "a journal entry for each new kind of outgoing connection";
    hubUrl = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "http://127.0.0.1:9428";
      description = "VictoriaLogs instance to send this host's journal to";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.services.connection-log = {
      description = "Log new outgoing connections by unit";
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        ExecStart = "${lib.getExe pkgs.bpftrace} -q -B line ${./connections.bt}";
        Restart = "always";
        RestartSec = "10s";
        CapabilityBoundingSet = [
          "CAP_BPF"
          "CAP_PERFMON"
          "CAP_SYS_ADMIN" # opening tracefs
          "CAP_SYS_RESOURCE"
        ];
        NoNewPrivileges = true;
        PrivateNetwork = true;
        PrivateTmp = true;
        ProtectHome = true;
        ProtectSystem = "strict";
      };
    };

    services.journald.upload = lib.mkIf (cfg.hubUrl != null) {
      enable = true;
      settings.Upload.URL = "${cfg.hubUrl}/insert/journald";
    };
  };
}
