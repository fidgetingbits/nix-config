{
  namespace,
  ...
}:
{
  ${namespace} = {
    # FIXME: need to setup a key first
    # atuin = {
    #   enable = true;
    #   sync.enable = true;
    # };
    ghostty.enable = true;
  };
  # ${namespace}.nix.withSecrets = lib.mkForce false;
}
