{ lib, config, ... }:
{
  services.sshguard =
    let
      time = lib.custom.time;
    in
    {
      enable = true;
      blocktime = time.hours 1;
      detection_time = time.days 2;
      blacklist_threshold = null; # Let every block expire
      # Failed logins are logged by sshd-session, not sshd
      services = [
        "sshd-session"
        "sshd"
      ];
    };
  systemd.services.sshguard.serviceConfig = {
    TimeoutStopSec = "2s"; # Default is 1m30s and holds up restart
    KillMode = "mixed";
  };

  environment = lib.optionalAttrs config.introdus.impermanence.enable {
    persistence = {
      "${config.hostSpec.persistFolder}".directories = [
        {
          # NOTE: systemd Dynamic User requires /var/lib/private to be 0700. See impermanence module
          directory = "/var/lib/sshguard";
          #user = "nobody";
          #group = "nogroup";
        }
      ];
    };
  };

}
