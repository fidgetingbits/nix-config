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

  systemd.user.tmpfiles.rules = [
    "L+ %h/backup - - - - /mnt/storage/backup/pa/"
  ];
}
