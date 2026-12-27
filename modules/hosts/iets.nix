{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.iets;
in
{
  options.${namespace}.iets = {
    classic.enable = lib.mkEnableOption "iets in place of the nix commands it implements, for faster evaluation";
    classic.nix = lib.mkPackageOption pkgs "nix" {
      extraDescription = "The real Nix, used for the daemon and as the fallback. Set this instead of `nix.package`.";
    };
  };

  config = lib.mkIf cfg.classic.enable {
    environment.systemPackages = [ pkgs.unstable.iets ];
    nix.package = pkgs.iets-classic.override { inherit (cfg.classic) nix; };
  };
}
