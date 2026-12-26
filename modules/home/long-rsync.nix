# long-rsync with the mail and ssh settings from hostSpec
{
  config,
  lib,
  pkgs,
  osConfig,
  namespace,
  ...
}:
{
  options.${namespace}.long-rsync.enable =
    lib.mkEnableOption "long-rsync, set up to mail the o-lan admins";

  config = lib.mkIf config.${namespace}.long-rsync.enable {
    home.packages = [
      (pkgs.long-rsync.overrideAttrs (_: {
        recipients = osConfig.hostSpec.email.olanAdmins;
        deliverer = osConfig.hostSpec.email.notifier;
        sshPort = osConfig.hostSpec.networking.ports.tcp.ssh;
      }))
    ];
  };
}
