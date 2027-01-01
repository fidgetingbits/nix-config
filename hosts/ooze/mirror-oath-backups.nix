{
  lib,
  config,
  pkgs,
  namespace,
  ...
}:
let
  backupCfg = config.${namespace}.services.backup;
  mirror-oath-backups = pkgs.writeShellApplication {
    name = "mirror-oath-backups";
    runtimeInputs = lib.attrValues {
      inherit (pkgs)
        rsync
        openssh
        gnused
        coreutils
        msmtp
        util-linux
        sudo
        systemd
        hostname
        ;
    };

    text =
      # bash
      ''
        export RECIPIENTS=${lib.escapeShellArg (lib.concatStringsSep ", " config.hostSpec.email.olanAdmins)};
        export DELIVERER=${config.hostSpec.email.notifier};
        export SSH_PORT=${toString config.hostSpec.networking.ports.tcp.ssh};
        export DEST_ADDRESS=${config.hostSpec.networking.subnets.o-lan.wg-subnet.hosts.moth.ip};
        export KEY_FILE=${backupCfg.borgSshKey};
        export KEY_AGENT=${lib.optionalString (backupCfg.borgSshAgent != null) backupCfg.borgSshAgent};
        ${lib.readFile ./mirror-oath-backups.sh}
      '';
  };
in
{
  environment.systemPackages = [
    mirror-oath-backups
  ];

  # Most olan systems backup daily to oath (non-NixOS box). This mirrors those
  # backups to moth. For backing up oath itself, see ./backup-oath.nix.
  #
  # For mirroring backups on NixOS systems, see
  # ../../modules/hosts/mirror-backups.nix
  systemd = {
    services."mirror-oath-backups" = {
      description = "Service to periodically mirror oath's backups to moth";
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      serviceConfig = {
        # NOTE: I'm not sure how important it is to inhibit this since the
        # backup command is actually executing on oath, but I'd still rather
        # avoid it
        ExecStart = # bash
          ''
            ${pkgs.systemd}/bin/systemd-inhibit \
              --why='Mirroring oath\'s backups' \
              --who='Backup Service' \
              --mode=block \
              ${lib.getExe mirror-oath-backups}
          '';
        RemainAfterExit = false;
      };
    };
    # Hosts prune their repos on oath but nothing else compacts them. This
    # compacts first and then mirrors, so moth gets the smaller repos.
    services."compact-oath-backups" = {
      description = "Compact the borg repos on oath, then mirror them to moth";
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      # Can run for many hours, so don't let a rebuild interrupt it
      restartIfChanged = false;
      serviceConfig.ExecStart = "${lib.getExe mirror-oath-backups} --compact";
    };
    timers."mirror-oath-backups" = {
      description = "Timer to trigger mirroring of oath backups";
      wantedBy = [ "timers.target" ];
      after = [ "network-online.target" ];
      requires = [ "network-online.target" ];
      timerConfig = {
        OnCalendar = "*-*-* 2:00:00";
        Persistent = true;
        RandomizedDelaySec = "1h";
      };
    };
    timers."compact-oath-backups" = {
      description = "Timer to trigger compacting of oath backups";
      wantedBy = [ "timers.target" ];
      after = [ "network-online.target" ];
      requires = [ "network-online.target" ];
      timerConfig = {
        # Outside of the backup times of the hosts that back up to oath
        OnCalendar = "*-*-01 12:00:00";
        Persistent = true;
      };
    };
  };

}
