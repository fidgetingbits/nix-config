{
  lib,
  namespace,
  ...
}:
{
  imports = map (f: lib.custom.relativeToRoot "home/common/optional/${f}") [
    "sops.nix"
  ];

  home.packages = lib.attrValues {

  };

  ${namespace}.system.ssh-motd.enable = true;
}
