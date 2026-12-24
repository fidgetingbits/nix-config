{
  config,
  lib,
  namespace,
  ...
}:
{
  options.${namespace}.gaming.enable = lib.mkEnableOption "Steam";

  config = lib.mkIf config.${namespace}.gaming.enable {
    # Must be installed at the system level
    # https://discourse.nixos.org/t/ssl-peer-certificate-or-ssh-remote-key-was-not-ok-when-launching-steam/40274
    programs.steam.enable = true;
    environment.variables = {
      STEAM_FORCE_DESKTOPUI_SCALING = config.hostSpec.scaling;
    };
  };
}
