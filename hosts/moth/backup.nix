{
  config,
  namespace,
  ...
}:
{
  ${namespace}.services = {
    backup-server = {
      enable = true;
      peer = "myth";
      owner = "aa";
      users = [
        "aa"
        "ta"
      ];
      # Moth local time. NOTE: Keep roughly in sync with myth times
      backupTime = "*-*-* 05:00:00";
      mirror = {
        time = "*-*-* 5:30:00";
        collections = [
          "aa"
          "ta"
        ];
      };
    };

    # Hosts that back up or mirror into this one
    backup-target.clients = [
      {
        name = "myth";
      }
      {
        name = "ooze";
        # Only mirrors oath's backups here (mirror-oath-backups)
        borg = "none";
      }
    ];
  };

  # Because we mirror from oath, which doesn't already use aa/ prefix for copying
  systemd.tmpfiles.rules = [
    "d /mnt/storage/mirror/aa 2770 ${config.users.users.borg.name} ${config.users.users.borg.group} -"
  ];

}
