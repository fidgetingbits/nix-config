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
    # GNOME turns on ibus with mkDefault. Outside GNOME it only shows a warning
    # at login
    i18n.inputMethod.enable = lib.mkOverride 900 false;
  })
  # Unlock the GNOME keyring on login, needed for auth even without GNOME
  (lib.mkIf config.services.displayManager.sddm.enable {
    security.pam.services.sddm.enableGnomeKeyring = lib.mkDefault true;
  })
]
