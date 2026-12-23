{
  config,
  lib,
  osConfig,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.settings.work;
  homeDirectory = config.home.homeDirectory;
in
{
  options.${namespace}.settings.work = {
    enable = lib.mkEnableOption "work tools and settings" // {
      default = osConfig.hostSpec.isWork;
      defaultText = lib.literalExpression "osConfig.hostSpec.isWork";
    };
  };
  config = lib.mkIf cfg.enable {
    # Credentials come from work.yaml
    ${namespace}.aws.enable = lib.mkDefault true;

    home = {
      packages = lib.attrValues { inherit (pkgs) burpsuite keepassxc; };
      # Set some environment variables to help automation for projects
      sessionVariables.WORK_SOURCE = "${homeDirectory}/work/source/";
    };
  };
}
