# Defaults for every desktop, derived from hostSpec
{
  config,
  lib,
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
  # Unlock the GNOME keyring on login, needed for auth even without GNOME
  (lib.mkIf config.services.displayManager.sddm.enable {
    security.pam.services.sddm.enableGnomeKeyring = lib.mkDefault true;
  })
]
