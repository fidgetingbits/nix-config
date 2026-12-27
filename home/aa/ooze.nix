{
  pkgs,
  lib,
  namespace,
  ...
}:
{
  ${namespace} = {
    sops.enable = true;
    helper-scripts.enable = true;
    gpg.enable = true;
    long-rsync.enable = true;
    atuin = {
      enable = true;
      sync.enable = true;
    };
  };

  home.packages = lib.attrValues {
    inherit (pkgs)
      screen # Needed for serial console attached to server
      ;
  };
}
