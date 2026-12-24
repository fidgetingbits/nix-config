{ lib, config, ... }:
{
  isNormalUser = true;
  extraGroups =
    let
      ifTheyExist = groups: lib.filter (group: lib.hasAttr group config.users.groups) groups;
    in
    lib.flatten [
      (ifTheyExist [
        "audio"
        "video"
        "networkmanager" # Join new wifi networks without an admin
      ])
    ];
}
