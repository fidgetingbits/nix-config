{
  lib,
  #  namespace,
  ...
}:
{
  imports = map (f: lib.custom.relativeToRoot "home/common/optional/${f}") [
    # FIXME: need to setup a key first
    # ${namespace}.atuin (enable + sync.enable)
    "ghostty.nix"
  ];
  # ${namespace}.nix.withSecrets = lib.mkForce false;

}
