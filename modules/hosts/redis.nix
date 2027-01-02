# Services use redis as a job queue, so keep what is still queued across reboots
{ config, lib, ... }:
let
  servers = lib.filterAttrs (_: server: server.enable) config.services.redis.servers;
in
lib.mkIf (servers != { }) {
  environment = lib.optionalAttrs config.introdus.impermanence.enable {
    persistence = {
      "${config.hostSpec.persistFolder}".directories = lib.mapAttrsToList (name: server: {
        directory = "/var/lib/redis${lib.optionalString (name != "") "-${name}"}";
        inherit (server) user group;
        mode = "0700";
      }) servers;
    };
  };
}
