{
  lib,
  namespace,
  ...
}:
{

  home.packages = lib.attrValues {

  };
  ${namespace}.system.ssh-motd.enable = true;
}
