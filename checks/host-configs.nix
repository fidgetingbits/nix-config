# Build each host's system.checks: the config files it generates, run through the
# checker of the program that reads them. A host's own build runs these too.
{
  self,
  pkgs,
  lib,
}:
lib.mapAttrs' (
  name: host:
  lib.nameValuePair "configs-${name}" (
    pkgs.linkFarm "configs-${name}" (
      lib.imap0 (i: check: {
        name = "${lib.toString i}-${check.name}";
        path = check;
      }) host.config.system.checks
    )
  )
) self.nixosConfigurations
