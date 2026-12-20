{
  lib,
  namespace,
  ...
}:
{
  imports = map lib.custom.relativeToRoot [
    "home/common/core"
  ];

  home.packages = lib.attrValues {

  };
  ${namespace}.system.ssh-motd.enable = true;
}
