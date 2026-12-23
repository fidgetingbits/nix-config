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
        key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICMso7GIZT7pDRxeE8xd+hkwUySI8v8LwvDn1gPJyGFK myth";
      }
      {
        name = "ooze";
        # Only mirrors oath's backups here (mirror-oath-backups)
        borg = "none";
        key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOLLKlQQu/pl8e/Vs3c60crZqjwhB/GV3C58EmTD/L1y ooze";
      }
    ];
  };

  # Because we mirror from oath, which doesn't already use aa/ prefix for copying
  systemd.tmpfiles.rules = [
    "d /mnt/storage/mirror/aa 2770 ${config.users.users.borg.name} ${config.users.users.borg.group} -"
  ];

}
