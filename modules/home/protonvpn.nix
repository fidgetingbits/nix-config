{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.protonvpn;
in
{
  options.${namespace}.protonvpn.enable = lib.mkEnableOption "Proton VPN client";

  config = lib.mkIf cfg.enable {
    home.packages = [ pkgs.proton-vpn ];
    programs.zsh.shellAliases = {
      disable-ipv6-leak = "nmcli con down pvpn-ipv6leak-protection";
    };
  };
}
