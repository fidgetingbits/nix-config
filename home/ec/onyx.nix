{
  pkgs,
  lib,
  namespace,
  ...
}:
{
  ${namespace} = {
    mouseCursor = "catppuccin";
    roles.simple-desktop.enable = true;
    chat.enable = true; # Signal
  };

  home.packages = lib.attrValues {
    inherit (pkgs)
      libreoffice
      ;
  };

  home.sessionVariables = {
    # This variable prevents the following from being spammed to the console constantly:
    # "MESA: warning: Support for this platform is experimental with Xe KMD, bug reports may be ignored."
    # See https://docs.mesa3d.org/envvars.html for details
    MESA_LOG_FILE = "/dev/null";
  };
}
