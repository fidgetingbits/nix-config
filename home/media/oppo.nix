{
  lib,
  #  namespace,
  ...
}:
{
  imports = map (f: lib.custom.relativeToRoot "home/common/optional/${f}") [
    # FIXME: need to setup a key first
    # "atuin.nix"
    "ghostty.nix"
  ];
  # ${namespace}.nix.withSecrets = lib.mkForce false;

  home.packages = lib.attrValues {

  };
}
