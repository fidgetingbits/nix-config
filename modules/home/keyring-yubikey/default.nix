# Open the GNOME login keyring with a YubiKey touch at login, for hosts whose
# disk is unlocked with the YubiKey. That leaves no typed passphrase for
# luks-keyring-unlock to use.
#
# The keyring has a random password, kept in ~/.local/share/keyring-yubikey and
# encrypted with age to touch-only identities of the YubiKeys. Run
# `keyring-yubikey setup` once per host. See docs/keyring.md.
{
  config,
  lib,
  pkgs,
  osConfig,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.keyring-yubikey;
  dataDir = "${config.xdg.dataHome}/keyring-yubikey";
  serials = lib.genAttrs cfg.keys (name: osConfig.yubikey.identifiers.${name});

  keyring-yubikey = pkgs.writers.writePython3Bin "keyring-yubikey" {
    libraries = lib.attrValues {
      inherit (pkgs.python3Packages) cryptography jeepney;
    };
    flakeIgnore = [
      "E203"
      "E501"
      "W503"
    ];
    makeWrapperArgs = [
      "--prefix"
      "PATH"
      ":"
      (lib.makeBinPath [
        pkgs.age
        pkgs.age-plugin-fido2-hmac
        pkgs.libnotify
        pkgs.yubikey-manager
      ])
      "--set"
      "KEYRING_YUBIKEY_DIR"
      dataDir
      "--set"
      "KEYRING_YUBIKEY_SERIALS"
      (lib.toJSON serials)
    ];
  } (lib.readFile ./keyring-yubikey.py);
in
{
  options.${namespace}.keyring-yubikey = {
    enable = lib.mkEnableOption "opening the GNOME login keyring with a YubiKey touch";
    keys = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "dark"
        "drzt"
      ];
      description = "Names from yubikey.identifiers of the YubiKeys that can open the keyring";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ keyring-yubikey ];

    systemd.user.services.keyring-yubikey = {
      Unit = {
        Description = "Open the GNOME login keyring with a YubiKey touch";
        # Shows the touch popup
        After = [ "yubikey-touch-detector.service" ];
        ConditionPathExists = "${dataDir}/password.age";
      };
      Service = {
        # It answers the keyring's password prompts until the touch. The session
        # waits until it has this name, but not for the touch
        Type = "dbus";
        BusName = "org.gnome.keyring.SystemPrompter";
        ExecStart = "${lib.getExe keyring-yubikey} unlock";
      };
      Install.WantedBy = [ "graphical-session-pre.target" ];
    };
  };
}
