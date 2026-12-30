# Unlock the user's GNOME keyring on autologin with the passphrase that unlocked LUKS.
#
# systemd-cryptsetup leaves the passphrase in root's kernel keyring for a couple
# of minutes. pam_systemd_loadkey hands it to the autologin PAM stack, where
# pam_gnome_keyring picks it up like a typed login password.
#
# The login keyring's own password has to be the LUKS passphrase. A new keyring
# gets it automatically. An existing one has to be changed once, or removed.
#
# Unlocking LUKS with a YubiKey or TPM leaves no passphrase. For YubiKeys, see
# modules/home/keyring-yubikey and docs/keyring.md.
{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  # NixOS puts the last autologin rule (permit) at 10300
  loadKeyOrder = 11000;
in
{
  options.${namespace}.luks-keyring-unlock.enable =
    lib.mkEnableOption "unlocking the GNOME keyring with the LUKS passphrase on autologin"
    // {
      default =
        config.services.displayManager.sddm.enable
        && config.services.displayManager.autoLogin.enable
        && config.boot.initrd.luks.devices != { };
      defaultText = lib.literalMD "on hosts with SDDM, autologin and LUKS";
    };

  config = lib.mkIf config.${namespace}.luks-keyring-unlock.enable {
    assertions = [
      {
        assertion =
          config.services.displayManager.sddm.enable && config.services.displayManager.autoLogin.enable;
        message = "${namespace}.luks-keyring-unlock only works with SDDM and autologin.";
      }
    ];

    security.pam.services.sddm-autologin.rules.auth = {
      systemd_loadkey = {
        order = loadKeyOrder;
        control = "optional";
        modulePath = "${config.systemd.package}/lib/security/pam_systemd_loadkey.so";
      };
      gnome_keyring = {
        order = loadKeyOrder + 100;
        control = "optional";
        modulePath = "${pkgs.gnome-keyring}/lib/security/pam_gnome_keyring.so";
      };
    };

    # Services get a private kernel keyring by default, which hides the passphrase
    systemd.services.display-manager.serviceConfig.KeyringMode = "inherit";
  };
}
