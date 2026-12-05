{
  inputs,
  lib,
  namespace,
  ...
}:
{
  imports =
    (map lib.custom.relativeToRoot (
      # FIXME: remove after fixing user/home values in HM
      [
        "home/common/core"
        "home/common/core/nixos.nix"
      ]
      ++ (map (f: "home/common/optional/${f}") [
        "sops.nix"
      ])
    ))
    ++ [

      # FIXME: Some weirdness. importing in modules/home/common/auto-styling.nix breaks actually styled systems even if they aren't importing this elsewhere? But not importing it on myth breaks the conditional
      inputs.stylix.homeModules.stylix
    ];
  stylix.autoEnable = false;

  home.packages = lib.attrValues {

  };

  ${namespace}.system.ssh-motd.enable = true;
}
