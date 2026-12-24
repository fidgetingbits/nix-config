{
  pkgs,
  config,
  lib,
  namespace,
  ...
}:
{
  options.${namespace}.liquidctl.enable = lib.mkEnableOption "liquidctl cooler initialization";

  config = lib.mkIf config.${namespace}.liquidctl.enable {
    environment.systemPackages = [ pkgs.liquidctl ];

    systemd.services.liquidctl = {
      description = "Liquidctl service";
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = [ "${pkgs.liquidctl}/bin/liquidctl initialize all" ];
      };
    };
  };
}
