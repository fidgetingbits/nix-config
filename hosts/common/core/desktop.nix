# Defaults for every desktop, derived from hostSpec
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (config.hostSpec) useWindowManager defaultDesktop;
in
lib.mkMerge [
  (lib.mkIf useWindowManager {
    introdus.plymouth.enable = lib.mkDefault true;
    services.fwupd.enable = lib.mkDefault true;
  })
  (lib.mkIf (lib.hasPrefix "niri" defaultDesktop) {
    introdus.niri.enable = lib.mkDefault true;
  })
  (lib.mkIf (defaultDesktop == "umbriel") {
    programs.umbriel = {
      enable = lib.mkDefault true;
      # The stable release only has a pre-1.0 snapshot
      package = lib.mkDefault pkgs.unstable.umbriel;
      portalPackage = lib.mkDefault pkgs.unstable.xdg-desktop-portal-umbriel;
    };
  })
  # Unlock the GNOME keyring on login, needed for auth even without GNOME
  (lib.mkIf config.services.displayManager.sddm.enable {
    security.pam.services.sddm.enableGnomeKeyring = lib.mkDefault true;
  })
]
