{
  pkgs,
  lib,
  osConfig,
  namespace,
  ...
}:
{
  imports = map (f: lib.custom.relativeToRoot "home/common/optional/${f}") [
    "sops.nix"
  ];

  ${namespace} = {
    helper-scripts.enable = true;
    gpg.enable = true;
    atuin = {
      enable = true;
      sync.enable = true;
    };
  };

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

}
