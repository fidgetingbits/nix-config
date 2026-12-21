# Qemu VM for deployment testing
{
  #inputs,
  lib,
  pkgs,
  ...
}:
{
  imports = lib.flatten [
    #inputs.nixos-facter-modules.nixosModules.facter
    #{ config.facter.reportPath = ./facter.json; }
    (lib.custom.scanPaths ./.) # Load all extra host-specific *.nix files
    (map lib.custom.relativeToRoot (
      [
        "hosts/common/core"
      ]
      ++
        # Optional common modules
        (map (f: "hosts/common/optional/${f}") [
          # Host-specific stuff
          "locale.nix"
          "sound.nix"
          "yubikey.nix"
        ])
    ))
  ];

  boot.initrd = {
    # FIXME: Not sure we need to be explicit with all, but testing virtio due to luks disk errors on qemu
    # This mostly mirrors what is generated on qemu from nixos-generate-config in hardware-configuration.nix
    # NOTE: May be important here for this to be kernelModules, not just availableKernelModules
    kernelModules = [
      "xhci_pci"
      "ohci_pci"
      "ehci_pci"
      "virtio_pci"
      # "virtio_scsci"
      "ahci"
      "usbhid"
      "sr_mod"
      "virtio_blk"
    ];
  };

  # We need IPv6 in order to access hetzner cloud
  #networking.networkmanager.enable = true;
  networking.enableIPv6 = lib.mkForce true;

  # Keyring, required for auth even without gnome
  # This is used by VSCode, so we want it to be enabled
  services.gnome.gnome-keyring.enable = true;
  # Automatically try to unlock gnome-keyring on login
  security.pam.services.sddm.enableGnomeKeyring = true;

  environment.systemPackages = lib.attrValues {
    inherit (pkgs)
      # window management
      snixembed # Old school system tray (talon icon, etc)

      # gnupg - see yubikey.nix
      paperkey # printed gpg key backup utilitie
      pinentry-curses # for gpg-agent
      pinentry-gnome3 # for gpg-agent
      ;
  };

  introdus = {
    plymouth.enable = true;
    niri.enable = true;
  };
}
