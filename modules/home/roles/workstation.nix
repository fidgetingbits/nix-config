# On for the primary user of a workstation host. Other users opt in themselves.
{
  config,
  osConfig,
  lib,
  namespace,
  ...
}:
{
  options.${namespace}.roles.workstation.enable = lib.mkEnableOption "the workstation role" // {
    default =
      osConfig.${namespace}.roles.workstation.enable
      && config.home.username == osConfig.hostSpec.primaryUsername;
  };

  config = lib.mkIf config.${namespace}.roles.workstation.enable {
    ${namespace} = {
      atuin = {
        enable = lib.mkDefault true;
        sync.enable = lib.mkDefault true;
      };
      audio-tools.enable = lib.mkDefault true;
      desktop.enable = lib.mkDefault true;
      development.enable = lib.mkDefault true;
      document.enable = lib.mkDefault true;
      ghostty.enable = lib.mkDefault true;
      gpg.enable = lib.mkDefault true;
      graphics.enable = lib.mkDefault true;
      gui-utilities.enable = lib.mkDefault true;
      helper-scripts.enable = lib.mkDefault true;
      media.enable = lib.mkDefault true;
      protonvpn.enable = lib.mkDefault true;
      sops.enable = lib.mkDefault true;
      yazi.enable = lib.mkDefault true;
    };
  };
}
