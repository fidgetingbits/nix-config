{
  pkgs,
  lib,
  osConfig,
  namespace,
  ...
}:
{
  imports = map lib.custom.relativeToRoot (
    [
      "home/common/core"
    ]
    ++
      # Optional common modules
      (map (f: "home/common/optional/${f}") [
        "helper-scripts"
        "sops.nix"
        "gpg.nix"
        "atuin.nix"
      ])
  );

  home.packages =
    (lib.attrValues {
      inherit (pkgs)
        screen # Needed for serial console attached to server
        ;
    })
    # FIXME: Define this once in a file each system imports, with other backup utilities
    ++ [
      (pkgs.long-rsync.overrideAttrs (_: {
        recipients = osConfig.hostSpec.email.olanAdmins;
        deliverer = osConfig.hostSpec.email.notifier;
        sshPort = osConfig.hostSpec.networking.ports.tcp.ssh;
      }))
    ];

  ${namespace}.system.ssh-motd.enable = true;
}
