{
  config,
  lib,
  namespace,
  ...
}:
let
  oozeTpmKey = lib.custom.tpmPublicKey "ooze" "backup";
in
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

    # Hosts that back up or mirror into this one, besides the peer (myth),
    # whose TPM key backup-server adds. ooze's TPM key is forwarded through
    # oath by mirror-oath-backups.
    backup-target.clients = lib.optional (oozeTpmKey != null) {
      name = "ooze-tpm";
      host = "ooze";
      # Repos that ooze keeps for the NAS boxes, see backup-external-host there
      repos = map (host: "${config.${namespace}.services.backup-target.repoDir}/${host}") [
        "oath"
        "onus"
      ];
      key = oozeTpmKey;
    };
  };

  # Because we mirror from oath, which doesn't already use aa/ prefix for copying
  systemd.tmpfiles.rules = [
    "d /mnt/storage/mirror/aa 2770 ${config.users.users.borg.name} ${config.users.users.borg.group} -"
  ];

}
