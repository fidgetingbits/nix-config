{
  lib,
  config,
  pkgs,
  namespace,
  ...
}:
let
  hostName = config.networking.hostName;
  tpmCfg = config.${namespace}.tpmSshKeys;
  # Use the TPM builder key once its .pub is in nix-secrets (just tpm-pubkeys)
  useTpmKey = tpmCfg.enable && lib.custom.tpmPublicKey hostName "builder" != null;
  tpmKey = tpmCfg.keys.builder;
  # Sign locally built paths, so builders accept them without trusting us
  signs = lib.custom.nixSigningKey hostName != null;
in
{
  options.${namespace}.distributed-builds.enable =
    lib.mkEnableOption "offloading nix builds to the other build hosts";

  config = lib.mkIf config.${namespace}.distributed-builds.enable {
    nix.distributedBuilds = true;
    nix.settings = {
      builders-use-substitutes = true;
      fallback = true;
      connect-timeout = 5;
    }
    // lib.optionalAttrs signs {
      secret-key-files = [ config.sops.secrets."keys/nix-signing".path ];
    };

    ${namespace}.tpmSshKeys.keys.builder = lib.mkIf tpmCfg.enable { };

    nix.buildMachines =
      let
        # I keep maxJobs low to try to more easily split between systems. Sometimes I get a job
        # on oppo that pins all CPU cores, but it's only 1-2 jobs, and so it sits waiting for the
        # next lock on oppo, rather than using oedo. FIXME: Need to see if there is a way to setup
        # smarter job scheduling from nix
        # ssh-ng lets the unprivileged builder build our derivations
        protocol = "ssh-ng";
        # With the TPM key, root's ssh config below selects it
        sshKey = if useTpmKey then null else "/root/.ssh/id_builder";
        buildMachines = [
          {
            hostName = "oppo";
            sshUser = "builder";
            inherit protocol sshKey;
            publicHostKey = "c3NoLWVkMjU1MTkgQUFBQUMzTnphQzFsWkRJMU5URTVBQUFBSUh2ZkIwLzNQdTZ5T0NhVG9uWXVQRGhiYW5mZG5GZ1VMOWY5TFM1cGdvNkggYWFAb3Bwbwo=";
            system = pkgs.stdenv.hostPlatform.system;
            supportedFeatures = [
              "nixos-test"
              "big-parallel"
              "kvm"
            ];
            speedFactor = 5;
            maxJobs = 5;
          }
          {
            hostName = "oedo";
            sshUser = "builder";
            inherit protocol sshKey;
            publicHostKey = "c3NoLWVkMjU1MTkgQUFBQUMzTnphQzFsWkRJMU5URTVBQUFBSUREdG9zSHIrMDdJcjQ0Q1FRQ0h3M05RYnlVT0tTaGo1azFZNXdrd1VwelUgYWFAb2Vkbwo=";
            system = pkgs.stdenv.hostPlatform.system;
            supportedFeatures = [
              "nixos-test"
              "big-parallel"
              "kvm"
            ];
            speedFactor = 4; # Favor oppo since oedo runs models
            maxJobs = 2;
          }
          # Seems slower than it's worth
          # {
          #   hostName = "ooze";
          #   sshUser = "builder";
          #   sshKey = "/root/.ssh/id_builder";
          #   publicHostKey = "c3NoLWVkMjU1MTkgQUFBQUMzTnphQzFsWkRJMU5URTVBQUFBSUk4SU92SHVwTXB4M3AxRFhDWmRaVVhuYnp1bDZhQ0liYWd1dCtxNCt5dUQgYWFAb296ZQo=";
          #   system = pkgs.stdenv.hostPlatform.system;
          #   supportedFeatures = [
          #     "nixos-test"
          #     "big-parallel"
          #     "kvm"
          #   ];
          #   speedFactor = 2;
          #   maxJobs = 8;
          # }
        ];
      in
      lib.filter (m: m.hostName != config.networking.hostName) buildMachines;

    sops.secrets =
      lib.optionalAttrs (!useTpmKey) {
        "keys/ssh/builder" = {
          owner = "root";
          path = "/root/.ssh/id_builder";
        };
      }
      // lib.optionalAttrs signs {
        "keys/nix-signing" = {
          owner = "root";
          mode = "0400";
        };
      };

    home-manager.users.root.home.file.".ssh/config".text =
      let
        genHostEntry =
          hostName:
          ''
            Host ${hostName}
              HostName ${hostName}.${config.hostSpec.domain}
              Port ${lib.toString config.hostSpec.networking.ports.tcp.ssh}
          ''
          + lib.optionalString useTpmKey (
            lib.concatMapStrings (l: "  ${l}\n") [
              "IdentityFile ${tpmKey.publicKey}"
              "IdentityAgent ${tpmKey.socket}"
              "IdentitiesOnly yes"
            ]
          );
        remoteMachines = lib.filter (m: m.hostName != "localhost") config.nix.buildMachines;
        hostNameList = map (machine: machine.hostName) remoteMachines;
      in
      lib.concatStringsSep "\n" (map genHostEntry hostNameList);
  };
}
