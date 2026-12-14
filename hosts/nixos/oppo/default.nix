{
  inputs,
  lib,
  pkgs,
  config,
  namespace,
  ...
}:
let
  powerUpCommands =
    # bash
    ''
      # Prevent USB devices from waking up the system
      if grep XHC0 /proc/acpi/wakeup | grep enabled; then
        echo "Disabling USB wakeup devices"
        echo XHC0 > /proc/acpi/wakeup
        echo XHC1 > /proc/acpi/wakeup
        echo XHC2 > /proc/acpi/wakeup
      fi
    '';
in
{
  imports = lib.flatten [
    # Common
    inputs.nixos-facter-modules.nixosModules.facter
    { config.facter.reportPath = ./facter.json; }
    (lib.custom.scanPaths ./.) # Load all extra host-specific *.nix files

    inputs.noctalia-greeter.nixosModules.default

    (map lib.custom.relativeToRoot (
      [
        "hosts/common/core"
        "hosts/common/core/nixos.nix"
      ]
      ++ (map (f: "hosts/common/optional/${f}") [

        # Host-specific stuff
        "keyd.nix"
        "locale.nix"
        "sound.nix"

        # Desktop environment and login manager
        # "x11.nix"

        #"hyprland.nix"
        # "gnome.nix"

        # "libvirt.nix"
        "yubikey.nix"

        # Network management
        "systemd-resolved.nix"

        # Gaming
        "gaming.nix"

        "remote-builder.nix"

        "fonts.nix"

        "nzxt.nix"

        "iphone-backup.nix"
      ])
    ))
  ];

  # FIXME: Move this
  # services.displayManager.noctalia-greeter = {
  #   enable = true;
  #   settings = {
  #     cursor = {
  #       theme = "Bibata-Modern-Ice";
  #       size = 24;
  #       path = pkgs.bibata-cursors;
  #     };
  #   };
  # };

  services.lgtv-control =
    let
      ogle = config.hostSpec.networking.subnets.tv.hosts.ogle;
    in
    {
      enable = true;
      inherit (ogle) ip;
      mac = lib.elemAt ogle.mac 0;
    };
  services.blueman.enable = true;

  boot = {
    # Cooling / RGB
    kernelModules = [
      "i2c-dev"
      "i2c-piix4"
      "amdgpu-i2c"
    ];

    initrd.kernelModules = [ "amdgpu" ];
    kernelParams = [
      "amdgpu.ppfeaturemask=0xfffd3fff" # https://kernel.org/doc/html/latest/gpu/amdgpu/module-parameters.html#ppfeaturemask-hexint
      "amdgpu.dcdebugmask=0x400" # Allegedly might help with some crashes
      "split_lock_detect=off" # Alleged gaming perf increase
    ];
    # Fix for XBox controller disconnects
    extraModprobeConfig = "options bluetooth disable_ertm=1 ";
  };

  hardware = {
    # xbox series s/x controller support
    xpadneo.enable = true;
    steam-hardware.enable = true;

    # Prevent crashes in steam on the Radeon 9070 XT
    # graphics.package = pkgs.unstable.mesa;
  };

  # Just set the console font, don't mess with the font settings
  #console.font = lib.mkDefault "${pkgs.terminus_font}/share/consolefonts/ter-v32n.psf.gz";
  console.earlySetup = lib.mkDefault true;

  networking.networkmanager.enable = true;
  networking.useDHCP = lib.mkDefault true;

  networking.networkmanager.ensureProfiles.profiles = {
    usb-eth = {
      connection = {
        id = "usb-eth";
        type = "ethernet";
        interface-name = "usb-eth";
      };
      ethernet = { };
      ipv4 = {
        method = "manual";
        addresses = config.hostSpec.networking.subnets.tv.hosts.oppo.ip + "/24";
      };
      ipv6 = {
        method = "disabled";
      };
    };
  };

  # Keyring, required for auth even without gnome
  security.pam.services.sddm.enableGnomeKeyring = true;

  environment.systemPackages = lib.attrValues {
    inherit (pkgs)
      liquidctl # control nxzt kraken rgb, not in home-manager because of udev rules
      ;
    # inherit (pkgs.introdus)
    #   strata
    #   ;
  };

  services.fwupd.enable = true;
  ${namespace} = {
    services.backup = {
      enable = true;
      borgBackupStartTime = "*-*-* 11:00:00";
      borgExcludes = [
        "${config.hostSpec.home}/movies"
        "${config.hostSpec.home}/.local/share/Steam"
      ];
    };
    modules.hardware.radeon.enable = true;
  };

  services.remoteLuksUnlock = {
    enable = true;
    notify.to = config.hostSpec.email.olanAdmins;
  };

  services.udev.extraRules = ''
    # ethernet device connected to TV for remote power on/off
    SUBSYSTEM=="net", ACTION=="add", ATTRS{idVendor}=="0b95", ATTRS{idProduct}=="7720", NAME="usb-eth"
    # usb mouse shouldn't turn on the tv
    SUBSYSTEM=="usb", ATTRS{idVendor}=="046d", ATTRS{idProduct}=="c539",  ATTR{power/wakeup}="disabled"
    ${lib.readFile "${pkgs.liquidctl}/lib/udev/rules.d/71-liquidctl.rules"}
  '';

  # Disable audio devices not connected so it doesn't auto revert when TV shuts off
  services.pipewire.wireplumber.extraConfig = {
    "51-disable-audio" = {
      "monitor.alsa.rules" = [
        {
          matches = [
            {
              "device.name" = "alsa_card.pci-0000_0d_00.6";
            }
          ];
          actions.update-props = {
            "device.profile" = "off";
          };
        }
      ];
    };
  };

  tunnels.cakes.enable = true;
  services.logind = {
    settings.Login = {
      HandlePowerKey = lib.mkForce "suspend";
      HandlePowerKeyLongPress = lib.mkForce "poweroff";
    };
  };

  #networking.granularFirewall.enable = true;

  powerManagement = {
    enable = true;
    cpuFreqGovernor = "ondemand";
  };

  # Power up and resume oneshot services. Copied existing oneshot services from
  # power-management.nix with modified names, since they got deprecated, but worked
  # fine for my use case
  # https://github.com/NixOS/nixpkgs/blob/b51242/nixos/modules/config/power-management.nix#L80
  systemd.services = {
    # Service executed before suspending/hibernating.
    sleep-actions-extra = {
      description = "Extra Sleep Actions";
      wantedBy = [ "sleep.target" ];
      before = [ "sleep.target" ];
      unitConfig.StopWhenUnneeded = true;
      preStop = powerUpCommands;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
    };

    # Service executed after boot, and stopped during shutdown
    post-boot-extra = {
      description = "Extra Post-Boot Actions";
      wantedBy = [ "multi-user.target" ];
      restartIfChanged = false;
      script = powerUpCommands;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
    };

    # Don't break a rebuild if wifi was disabled in the gui
    # seems like rf-kill will timeout
    dhcpcd = {
      stopIfChanged = false;
      restartIfChanged = false;
    };
  };

  # Enable WoL port
  networking.firewall = {
    allowedUDPPorts = [ 9 ];
  };

  # nixpkgs.config.rocmSupport = config.hostSpec.useRocm;

  introdus = {
    niri.enable = true;
    plymouth.enable = true;
    # services.silent-sddm.enable = lib.mkForce false;
  };

  # ${namespace} = {
  #   services.llama-swap = {
  #     enable = true;
  #     preload = [
  #       "Strata Qwen IQ2_XS"
  #     ];
  #     allowedHosts = [
  #       "ossa"
  #     ];
  #   };
  # };

}
