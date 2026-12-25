{
  config,
  namespace,
  ...
}:
{
  ${namespace}.services = {
    backup-server = {
      enable = true;
      peer = "moth";
      owner = "aa";
      users = [
        "pa"
        "aa"
      ];
      # Myth local time. NOTE: Keep roughly in sync with moth times
      backupTime = "*-*-* 04:30:00";
      mirror = {
        time = "*-*-* 4:00:00";
        leafs = [ "pa" ];
        collections = [ "aa" ];
      };
    };

    # Hosts that back up or mirror into this one
    backup-target.clients = [
      {
        name = "moth";
      }
    ];
  };

  systemd.tmpfiles.rules = [
    "d+ /mnt/storage/share/ 2770 ${config.users.users.aa.name} ${config.users.users.aa.group} -"
  ];

}
