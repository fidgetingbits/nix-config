{
  inputs,
  pkgs,
  config,
  lib,
  secrets,
  namespace,
  ...
}:
let
  virtLib = inputs.nixvirt.lib;
in
{
  imports = [ inputs.nixvirt.nixosModules.default ];

  options.${namespace}.libvirt.enable = lib.mkEnableOption "libvirt and virt-manager VMs";

  config = lib.mkIf config.${namespace}.libvirt.enable {
    boot.kernelModules = [ "vfio-pci" ];

    # Allow the `virbr0` network bridge through the firewall.
    networking.firewall.trustedInterfaces = [ "virbr0" ];

    # Enable yubikey, and other usb, redirection into a QEMU image
    # https://github.com/NixOS/nixpkgs/issues/39618
    virtualisation.spiceUSBRedirection.enable = true;

    virtualisation.libvirtd = {
      enable = true;
      # firewallBackend = "nftables";
      # WARNING: I get restart failures due to libvirt_network table missing when
      # using nftables
      firewallBackend = "iptables";
      qemu = {
        package = pkgs.qemu_kvm;
        runAsRoot = true;
        # HW TPM Emulation (need to check what systems I have already have hw TPM that could be used)
        swtpm.enable = true;
        # Allow shared folder with window's hosts - https://discourse.nixos.org/t/virt-manager-cannot-find-virtiofsd/26752/9
        # requires manual setup on the guest of winfsp and virtio-win-guest-tools
        # https://github.com/virtio-win/kvm-guest-drivers-windows/wiki/Virtiofs:-Shared-file-system#guest
        vhostUserPackages = [ pkgs.virtiofsd ];
      };
    };

    virtualisation.libvirt = {
      enable = true;
      connections."qemu:///system" = {
        networks = [
          {
            active = true;
            definition = virtLib.network.writeXML {
              uuid = "8e91d351-e902-4fce-99b6-e5ea88ac9b80";
              name = "vm-lan";
              forward = {
                mode = "nat";
                nat = {
                  nat = {
                    port = {
                      start = 1024;
                      end = 65535;
                    };
                  };
                  ipv6 = false;
                };
              };
              bridge = {
                name = "virbr0";
                stp = true;
                delay = 0;
              };
              ipv6 = false;
              ip =
                let
                  subnet = secrets.networking.subnets.vm-lan;
                in
                {
                  address = subnet.gateway;
                  netmask = "255.255.255.0";
                  dhcp = {
                    range = {
                      start = "${subnet.triplet}.100";
                      end = "${subnet.triplet}.254";
                    };
                    # Static IP addresses. Some hosts need lists of mac addresses
                    # elsewhere, so here we just pop first mac for the virt host,
                    # as those won't have multiple macs I think
                    # FIXME: The host from subnet.hosts has way more fields than what
                    # https://libvirt.org/formatnetwork.html#addressing needs, so we need to filter them out
                    host =
                      lib.attrValues subnet.hosts
                      # nixfmt hack
                      |> lib.map (
                        host:
                        if lib.isList host.mac then
                          lib.mapAttrs (name: value: if name == "mac" then lib.elemAt value 0 else value) host
                        else
                          host
                      );
                  };
                };
            };
          }
        ];
      };
    };

    # Need to add [File (in the menu bar) -> Add connection] when start for the first time
    programs.virt-manager.enable = true;

    systemd.services.nixvirt = {
      after = [
        "network-online.target"
        "libvirtd.service"
      ];
      requires = [ "network-online.target" ];

      serviceConfig = {
        Restart = "on-failure";
        RestartSec = "5s";
        StartLimitBurst = 3;
      };
    };

    environment = {
      systemPackages = [
        # QEMU/KVM(HostCpuOnly), provides:
        #   qemu-storage-daemon qemu-edid qemu-ga
        #   qemu-pr-helper qemu-nbd elf2dmp qemu-img qemu-io
        #   qemu-kvm qemu-system-x86_64 qemu-system-aarch64 qemu-system-i386
        pkgs.qemu_kvm

        # Install QEMU(other architectures), provides:
        #   ......https://github.com/NixOS/nixpkgs/issues/501336
        #   qemu-loongarch64 qemu-system-loongarch64
        #   qemu-riscv64 qemu-system-riscv64 qemu-riscv32  qemu-system-riscv32
        #   qemu-system-arm qemu-arm qemu-armeb qemu-system-aarch64 qemu-aarch64 qemu-aarch64_be
        #   qemu-system-xtensa qemu-xtensa qemu-system-xtensaeb qemu-xtensaeb
        #   ......
        pkgs.qemu
      ];
    }
    // lib.optionalAttrs config.introdus.impermanence.enable {
      persistence = {
        "${config.hostSpec.persistFolder}".directories = [
          "/var/lib/libvirt"
          "/var/lib/systemd" # Fixes https://github.com/NixOS/nixpkgs/issues/501336
        ];
      };
    };

    users.users.${config.hostSpec.primaryUsername} = {
      extraGroups = [ "libvirtd" ];
    };
  };
}
