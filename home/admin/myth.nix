{
  lib,
  namespace,
  ...
}:
{
  imports = map lib.custom.relativeToRoot (
    # FIXME: remove after fixing user/home values in HM
    [
      "home/common/core"
    ]
    ++ (map (f: "home/common/optional/${f}") [
      "sops.nix"
    ])
  );

  home.packages = lib.attrValues {

  };

  ${namespace}.system.ssh-motd.enable = true;
}
