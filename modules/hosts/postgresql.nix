{
  lib,
  config,
  pkgs,
  ...
}:
lib.mkIf config.services.postgresql.enable {
  # 26.11 error
  services.postgresql.package = pkgs.postgresql_17;
  # FIXME: Enable something to backup atuin/postgresql. See mic92 postgresqlBackup
  environment = lib.optionalAttrs config.introdus.impermanence.enable {
    persistence = {
      "${config.hostSpec.persistFolder}".directories = [ "/var/lib/postgresql" ];
    };
  };
}
