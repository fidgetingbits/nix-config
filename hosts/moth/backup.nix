{
  config,
  namespace,
  ...
}:
{
  ${namespace}.services.backup-server = {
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

  # Because we mirror from oath, which doesn't already use aa/ prefix for copying
  systemd.tmpfiles.rules = [
    "d /mnt/storage/mirror/aa 2770 ${config.users.users.borg.name} ${config.users.users.borg.group} -"
  ];

  # Allow other servers to mirror their backups into moth
  users.users.borg.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICMso7GIZT7pDRxeE8xd+hkwUySI8v8LwvDn1gPJyGFK myth"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOLLKlQQu/pl8e/Vs3c60crZqjwhB/GV3C58EmTD/L1y ooze"
  ];
}
