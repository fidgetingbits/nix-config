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
    mouseCursor = "catppuccin";
    roles.simple-desktop.enable = true;
  };
  # ${namespace}.nix.withSecrets = lib.mkForce false;
}
