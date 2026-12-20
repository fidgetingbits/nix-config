{
  lib,
  namespace,
  ...
}:
{
  imports = map (f: lib.custom.relativeToRoot "home/common/optional/${f}") [
    "sops.nix"
  ];

  ${namespace}.system.ssh-motd.enable = true;
}
