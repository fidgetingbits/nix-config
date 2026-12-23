{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.wine;
  wine = pkgs.writeShellScriptBin "wine" ''
    # Supress unhelpful warnings
    export WINEDEBUG=-all
    # Disable looking for Gecko support
    export WINEDLLOVERRIDES="mscoree,mshtml="
    exec ${pkgs.wineWow64Packages.stable}/bin/wine "$@"
  '';
in
{
  options.${namespace}.wine.enable = lib.mkEnableOption "wine wrapper";

  config = lib.mkIf cfg.enable {
    home.packages = [
      wine
      # pkgs.wineWowPackages.stable # 32- and 64-bit
    ];
  };
}
