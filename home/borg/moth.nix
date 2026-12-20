{
  lib,
  ...
}:
{
  imports = map lib.custom.relativeToRoot [
    "home/common/core"
  ];

  home.packages = lib.attrValues {
  };
}
