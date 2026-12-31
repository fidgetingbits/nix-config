# Orchestrate additional backup mirroring logic for
# non-declarative hosts on o-lan

# This is a wrapper around borg-backup-paths that allows us to backup folders
# from the nas, but from ooze. This allows us to be more declarative,
# at the expense of some extra network ping pong. But I don't want to
# maintain scripts on the NAS itself anymore.
#
# This relies on having the NAS share mounted via cifs/nfs. Otherwise we can
# mostly rely on default settings. Since we are backing up oath, we backup to
# moth instead

{
  config,
  namespace,
  ...
}:
let
  inherit (config.hostSpec.networking.subnets.o-lan.wg-subnet.hosts) moth;
  backupCfg = config.${namespace}.services.backup;
in
{
  ${namespace}.backup-external-host = {
    enable = true;
    hosts = [
      rec {
        host = "oath";
        server = "moth";
        # NOTE: this path corresponds to /volume1/shared/ on oath
        mountPath = "/home/${config.hostSpec.primaryUsername}/mount/${host}";
        folders = [
          "art"
          "audio"
          "documents"
          "ebooks"
          # "images" - These are in immich now
          "logs"
          "public"
          # "unsorted"
          "video"
          # "work" # FIXME: revisit
        ];
      }

      rec {
        host = "onus";
        server = "moth";
        # NOTE: this path corresponds to /volume1/shared/ on onus
        mountPath = "/home/${config.hostSpec.primaryUsername}/mount/${host}";
        folders = [
          "test"
        ];
      }
    ];
  };

  # Back up to moth over the VPN. Redirecting ssh keeps the server's name, so the
  # repo location and the known_hosts entry stay the same.
  programs.ssh.extraConfig = ''
    Match originalhost moth user ${backupCfg.borgUser}
      HostName ${moth.ip}
      HostKeyAlias ${
        if backupCfg.borgPort == 22 then "moth" else "[moth]:${toString backupCfg.borgPort}"
      }
  '';
}
