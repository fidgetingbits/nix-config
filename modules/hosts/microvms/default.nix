# WIP module for setting up microvms, currently geared towards agents
# but slowly migrating towards being more generic
#
# Inspiration from:
# https://github.com/jasonodoom/nixos-configs/blob/17b43a1/framework-desktop/modules/ai-microvms.nix
# https://github.com/FintanH/fintos/blob/67dd2c/microvm/base.nix

{
  config,
  pkgs,
  lib,
  inputs,
  outputs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.microvms;

  user = config.hostSpec.primaryUsername;
in
{
  # NOTE: See ./vpn.nix for additional sub option
  options.${namespace}.microvms = {
    # Base directory for:
    # 1) data shared with only this microvm: ${sharedDir}/shared/<vm-name>/
    # 2) data shared across microvms ${sharedDir}/vms-shared/
    sharedDir = lib.mkOption {
      type = lib.types.str;
      default = "/home/${user}/dev/ai/";
      description = "Base folder used for sharing folders with a given microvm";
    };
    interVmSharedDir = lib.mkOption {
      type = lib.types.str;
      default = "vms-shared";
      description = "Folder name inside ${
        config.${namespace}.microvms.sharedDir
      } where all VMs have a shared folder";
    };
    vmBridge = lib.mkOption {
      type = lib.types.str;
      default = "vbr-microvms";
      description = "Name of the virtual bridge used for the microvm network";
    };
    vmLan = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      description = "The attrset describing the network the microvms live on";
    };

    remoteHosts = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "oedo" ];
      description = "Other hosts whose microvms this host logs in to. Their microvms have to accept this host's login key in hostAuthorizedKeys";
    };
    reachableVms = lib.mkOption {
      type = lib.types.attrsOf lib.types.raw;
      readOnly = true;
      internal = true;
      default =
        map (host: outputs.nixosConfigurations.${host}.config.microvm.vms) cfg.remoteHosts
        |> lib.foldl' (acc: vms: acc // vms) config.microvm.vms;
      description = "Microvms on this host and on remoteHosts";
    };

    extraInputRules = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Extra firewall rules to be added for the microvm network";
    };

    extraDescriptions = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      description = "List of extra microvm description in addition to local host";
      default = [ ];
    };

    # FIXME: Finish this
    remoteAllowedPorts = lib.mkOption {
      type = lib.types.listOf (
        lib.types.submodule {
          options = {
            # FIXME: Make this a type that allows set to be generated
            interface = lib.mkOption {
              type = lib.types.str;
              description = "The ingress interface (e.g., wg-microvms)";
            };
            # FIXME: Make this a type that allows set to be generated
            source = lib.mkOption {
              type = lib.types.str;
              description = "The source CIDR (e.g., 10.0.7.0/24)";
            };
            proto = lib.mkOption {
              type = lib.types.str;
              default = "tcp";
              description = "tcp or udp";
            };
            # FIXME: Make this a type that allows set to be generated
            port = lib.mkOption {
              type = lib.types.int;
              description = "The destination port";
            };
          };
        }
      );
      default = [ ];
      description = "List of ports to allow from remote networks into the microvm mark system.";
    };
  };

  imports = [
    inputs.microvm.nixosModules.host
    ./network.nix
    ./vpn.nix
  ];

  config = lib.mkIf (lib.length (lib.attrNames config.microvm.vms) != 0) {

    systemd.tmpfiles.rules = [
      "d ${cfg.sharedDir}               0750 ${config.hostSpec.primaryUsername} users -"
      "d ${cfg.sharedDir}/shared        0750 ${config.hostSpec.primaryUsername} users -"
      "d ${cfg.sharedDir}/${cfg.interVmSharedDir} 0750 1000 1000 -"
      "d /run/microvm-secrets/        0750 root  kvm   -"
    ]
    ++ (
      config.microvm.vms
      |> lib.attrNames
      |> map (name: [
        "d ${cfg.sharedDir}/shared/${name}      0750 ${config.hostSpec.primaryUsername} users -"
        "d /run/microvm-secrets/${name} 0750 root  kvm   -"
      ])
      |> lib.flatten
    );

    # IMPORTANT: It seems templates don't work. You can set path to point
    # into a folder mounted into the VM, but it will still symlink into
    # /run/secrets/rendered/ and that folder won't actually exist on the VM
    sops.secrets =
      config.microvm.vms
      |> lib.attrNames
      |> lib.map (name: {
        "microvms/keys/ssh/${name}" = {
          owner = "root";
          group = "root";
          mode = "0400";
        };
      })
      |> lib.mergeAttrsList;

    # The secrets defined above won't be directly accessible in the virtiofs share
    # if placed with .path, because they are a symlink. So this service copies
    # the contents directly
    systemd.services.microvm-prepare-secrets = {
      description = "Stage SOPS secrets for microVM";
      # Also run on every switch, after activation has put new secrets in place
      wantedBy = [
        "multi-user.target"
        "sysinit-reactivation.target"
      ];
      partOf = [ "sysinit-reactivation.target" ];
      after = [ "sops-install-secrets.service" ];
      before = map (name: "microvm-virtiofsd@${name}.service") (lib.attrNames config.microvm.vms);

      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };

      # systemd.tmpfiles.rules already handled dir creation
      script =
        config.microvm.vms
        |> lib.attrNames
        |> lib.map (name:
        # bash
        ''
          cp --remove-destination ${
            config.sops.secrets."microvms/keys/ssh/${name}".path
          } /run/microvm-secrets/${name}/ssh_host_key
        '')
        |> lib.concatStringsSep "\n";
    };

    environment = {
      systemPackages = [ inputs.microvm.packages.${pkgs.stdenv.hostPlatform.system}.microvm ];
    }
    // lib.optionalAttrs config.introdus.impermanence.enable {
      persistence.${config.hostSpec.persistFolder}.directories =
        lib.mkIf config.introdus.impermanence.enable
          [
            config.microvm.stateDir
          ];
    };

    programs.ssh.knownHosts =
      cfg.remoteHosts
      |> map (
        host: lib.custom.microvmKnownHosts host outputs.nixosConfigurations.${host}.config.microvm.vms
      )
      |> lib.foldl' lib.mergeAttrs (
        lib.custom.microvmKnownHosts config.networking.hostName config.microvm.vms
      );

    networking.hosts =
      cfg.reachableVms
      |> lib.attrNames
      |> lib.map (name: {
        "${cfg.reachableVms.${name}.specialArgs.vmSpecs.ip}" = [ name ];
      })
      |> lib.mergeAttrsList;
  };
}
