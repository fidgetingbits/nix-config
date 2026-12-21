{
  pkgs,
  config,
  inputs,
  lib,
  secrets,
  ...
}:
let
  sopsFolder = (lib.toString inputs.nix-secrets) + "/sops";
  workSecrets = "${sopsFolder}/work.yaml";
  vpnProfiles = secrets.work.vpn.profiles;
in
{
  sops.secrets = {
    "vpn/client.crt" = {
      owner = config.users.users.${config.hostSpec.primaryUsername}.name;
      inherit (config.users.users.${config.hostSpec.primaryUsername}) group;
      sopsFile = "${workSecrets}";
    };
    "vpn/client.key" = {
      owner = config.users.users.${config.hostSpec.primaryUsername}.name;
      inherit (config.users.users.${config.hostSpec.primaryUsername}) group;
      sopsFile = "${workSecrets}";
    };
  }
  // lib.attrsets.mergeAttrsList (
    lib.map (vpn: {
      # IMPORTANT: These must be root owned
      "vpn/${vpn}" = {
        path = "/etc/NetworkManager/system-connections/${vpn}.nmconnection";
        sopsFile = "${workSecrets}";
      };
    }) vpnProfiles
  );

  # FIXME: This should be a dispatcher script started when the VPN is connected...
  systemd.services.vpn-monitor = {
    description = "Monitor VPN connections";
    after = [
      "network.target"
      "NetworkManager.service"
    ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.bash}/bin/bash ${pkgs.writeScript "monitor-vpn.sh" ''
        #!/usr/bin/env bash
        ${pkgs.systemd}/bin/journalctl -u NetworkManager -f | \
        ${pkgs.gnugrep}/bin/grep --line-buffered "VPN connection .* disconnected" | \
        while read line; do
          # Runs as root, so send to the user's session bus
          ${lib.getExe' pkgs.util-linux "runuser"} -u ${config.hostSpec.primaryUsername} -- env \
            DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u ${config.hostSpec.primaryUsername})/bus" \
            ${pkgs.libnotify}/bin/notify-send "VPN Disconnected" "$line" || true
        done
      ''}";
      Restart = "always";
      RestartSec = "10s";
    };
  };

}
