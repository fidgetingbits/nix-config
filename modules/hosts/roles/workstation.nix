# A desktop I sit at
{
  config,
  lib,
  namespace,
  ...
}:
{
  options.${namespace}.roles.workstation.enable = lib.mkEnableOption "the workstation role";

  config = lib.mkIf config.${namespace}.roles.workstation.enable {
    ${namespace} = {
      fonts.enable = lib.mkDefault true;
      icons.enable = lib.mkDefault true;
      keyd.enable = lib.mkDefault true;
      locale.enable = lib.mkDefault true;
      resolved.enable = lib.mkDefault true;
    };
  };
}
