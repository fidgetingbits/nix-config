{
  description = "Fidgeting Nix";
  outputs =
    {
      self,
      nixpkgs,
      flake-parts,
      introdus,
      nix-secrets,
      ...
    }@inputs:
    let
      inherit (self) outputs;
      inherit (nixpkgs) lib;
      namespace = "fidgetingbits"; # namespace for our custom modules. Snowfall lib style

      introdusLib = introdus.lib.mkIntrodusLib {
        inherit (nixpkgs) lib;
        secrets = nix-secrets;
      };
      customLib = nixpkgs.lib.extend (
        self: super: {
          custom =
            introdusLib
            # NOTE: This overrides introdusLib entries with local changes via
            # '//' in case I want to test something
            // (import ./lib {
              inherit (nixpkgs) lib;
              secrets = nix-secrets;
            });
        }
      );
      secrets = nix-secrets.mkSecrets nixpkgs customLib;

      # specialArgs shared by full and minimal host builds
      commonSpecialArgs = {
        inherit
          inputs
          outputs
          namespace
          secrets
          ;
        lib = customLib;
      };

      mkHost = host: extraSpecialArgs: extraModules: {
        ${host} = lib.nixosSystem {
          # Allow extra inputs to be added without needing a separate name
          specialArgs = commonSpecialArgs // extraSpecialArgs;
          modules = [
            ./hosts/${host}
          ]
          # Every host but the iso builds on hosts/common/core
          ++ lib.optional (host != "iso") ./hosts/common/core
          # Hardware detection from a facter report, if the host has one. A host can
          # opt out with `facter.reportPath = lib.mkForce null;` (see okra).
          ++ lib.optionals (lib.pathExists ./hosts/${host}/facter.json) [
            inputs.nixos-facter-modules.nixosModules.facter
            { facter.reportPath = ./hosts/${host}/facter.json; }
          ]
          ++ extraModules;
        };
      };

      # FIXME: Move this
      # Bare minimum configuration for a host for faster initial install testing
      mkMinimalHost = host: {
        "${host}Minimal" = lib.nixosSystem {
          # FIXME: This will break when we add aarch64, so set it via in hostSpec maybe?
          system = "x86_64-linux";
          specialArgs = commonSpecialArgs;
          modules = lib.flatten (
            [
              # FIXME: See if we can lift this from elsewhere now that we aren't standalone
              {
                nixpkgs.overlays = [
                  outputs.overlays.unstable
                  introdus.overlays.default
                ];
              }
              inputs.home-manager.nixosModules.home-manager
            ]
            ++
              # FIXME: If this moves to introdus, the hosts path need to become relative to the caller
              # not introdus
              (map customLib.custom.relativeToRoot [
                # Minimal modules for quick setup
                "modules/hosts/host-spec.nix"
                # FIXME: verify this gets auto-loaded
                # "modules/hosts/impermanence"

                "hosts/${host}/host-spec.nix"
                "hosts/${host}/disks.nix"
                # FIXME: Need to add network if it exists?

                "hosts/common/optional/minimal-configuration.nix"
              ])
            ++ lib.optional (lib.pathExists ./hosts/${host}/core.nix) (
              customLib.custom.relativeToRoot "hosts/${host}/core.nix"
            )
            ++ lib.optional (lib.pathExists ./hosts/${host}/facter.json) [
              inputs.nixos-facter-modules.nixosModules.facter
              {
                config.facter.reportPath = customLib.custom.relativeToRoot "hosts/${host}/facter.json";
              }
            ]
          );
        };
      };

      mkHostConfigs =
        hosts:
        lib.foldl (acc: set: acc // set) { } (
          (lib.map (host: mkHost host { } [ ]) hosts)
          ++ (lib.map mkMinimalHost (lib.filter (h: h != "iso") hosts))
        );
      # Every directory under hosts/ is a host, except hosts/common (shared config)
      hosts = lib.attrNames (
        lib.filterAttrs (name: type: type == "directory" && name != "common") (lib.readDir ./hosts)
      );

      # hostSpec of every host, without evaluating the rest of its config. Use this
      # instead of nixosConfigurations.<host>.config.hostSpec to look at other hosts
      hostSpecs = lib.genAttrs hosts (
        host:
        (lib.evalModules {
          specialArgs = commonSpecialArgs;
          modules = [
            "${introdus}/modules/nixos/host-spec.nix"
            ./modules/hosts/host-spec.nix
            ./hosts/${host}/host-spec.nix
            { options.assertions = lib.mkOption { type = lib.types.listOf lib.types.raw; }; }
          ];
        }).config.hostSpec
      );
    in
    flake-parts.lib.mkFlake { inherit inputs; } {
      flake = {
        overlays = import ./overlays {
          inherit inputs lib secrets;
        };
        lib = {
          inherit
            mkHost
            customLib
            secrets
            hostSpecs
            ;
        };
        nixosConfigurations = mkHostConfigs hosts;
      };
      systems = [
        "x86_64-linux"
      ];
      perSystem =
        { system, ... }:
        let
          pkgs = import nixpkgs {
            inherit system;
            overlays = [
              introdus.overlays.default
              nix-secrets.overlays.default
              self.overlays.default
            ];
          };
          formatter = inputs.introdus.formatter.${system};
        in
        rec {
          _module.args.pkgs = pkgs;
          packages = lib.packagesFromDirectoryRecursive {
            callPackage = lib.callPackageWith pkgs;
            directory = ./pkgs;
          };
          # FIXME: There might be a better way to auto-integrate the introdus formatter
          checks =
            import ./checks {
              inherit
                inputs
                pkgs
                system
                lib
                formatter
                ;
            }
            // import ./checks/eval-hosts.nix { inherit self pkgs lib; }
            // import ./checks/host-configs.nix { inherit self pkgs lib; };
          inherit formatter;
          devShells = import ./shell.nix {
            inherit
              checks
              inputs
              system
              pkgs
              lib
              ;
          };
        };
    };

  inputs = {

    #################### Core Nix Sources ####################

    # People recommend using the tarball but, channels.nixos.org is _awfully_ slow
    # and the chinese mirror has wacky dates that fuck up the boot entries
    # nixpkgs.url = "https://channels.nixos.org/nixos-26.05/nixexprs.tar.zst";
    # nixpkgs.url = "https://mirrors.tuna.tsinghua.edu.cn/nix-channels/nixos-26.05/nixexprs.tar.zst";
    # nixpkgs-unstable.url = "https://channels.nixos.org/nixos-unstable/nixexprs.tar.zst";
    # nixpkgs-unstable.url = "https://mirrors.tuna.tsinghua.edu.cn/nix-channels/nixos-unstable/nixexprs.tar.zst";
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.11";
    # See scripts/patch-nixpkgs.sh
    nixpkgs-unstable.url = "github:fidgetingbits/nixpkgs/patched";
    nixpkgs-unstable-upstream.url = "github:nixos/nixpkgs/nixos-unstable";
    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };

    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    #################### Utilities ####################

    # Utility wrappers
    wrappers = {
      url = "github:BirdeeHub/nix-wrapper-modules";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Secret management
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    impermanence = {
      url = "github:nix-community/impermanence";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Only the NixOS module; the tool comes from nixpkgs-unstable-upstream
    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.2.0";
      flake = false;
    };

    # Only the library, which checks systemd units in modules/hosts/auto/systemd-checks.nix
    systemd-nix = {
      url = "github:lucperkins/systemd.nix";
      flake = false;
    };

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    iets = {
      url = "github:numtide/iets";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Modern nixos-hardware alternative
    nixos-facter-modules.url = "github:nix-community/nixos-facter-modules";
    nixos-hardware = {
      url = "github:nixos/nixos-hardware";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    microvm = {
      url = "github:microvm-nix/microvm.nix";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.spectrum.follows = "nixpkgs";
    };

    pre-commit-hooks = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Voice dictation. Allows using rocm builds not in nixpkgs
    voxtype = {
      url = "github:peteonrails/voxtype/v2.0.0";
      # url = "github:fidgetingbits/voxtype";
      # url = "github:fidgetingbits/voxtype/claude/rebase-1.4.0-nix-fixes";
      inputs.nixpkgs.follows = "nixpkgs"; # unstable causes too many rebuilds
    };

    ##
    # LLM
    ##

    # Strix Halo optimized inference engine
    gufo = {
      url = "github:gufo-org/gufo";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    # Qwen 3.8 Flash Next on oppo
    # strata = {
    #   url = "github:Niko1221/Strata";
    #   inputs.nixpkgs.follows = "nixpkgs-unstable";
    # };

    nix-sweep = {
      url = "github:jzbor/nix-sweep/v0.7.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Ad-blocking host list
    adblock-hosts = {
      url = "github:StevenBlack/hosts";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixvirt = {
      url = "https://flakehub.com/f/AshleyYakeley/NixVirt/*.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    firefox-addons = {
      url = "gitlab:rycee/nur-expressions?dir=pkgs/firefox-addons";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    talon-nix = {
      url = "github:fidgetingbits/talon-nix?ref=overrides";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    noctalia = {
      url = "github:noctalia-dev/noctalia";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    noctalia-greeter = {
      url = "github:noctalia-dev/noctalia-greeter";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-assets = {
      url = "github:fidgetingbits/nix-assets";
    };

    pwndbg = {
      url = "github:pwndbg/pwndbg";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    #################### Ricing ####################
    stylix = {
      url = "github:danth/stylix/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    silentSDDM = {
      url = "github:uiriansan/SilentSDDM";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    #################### Personal ####################
    nix-secrets = {
      # url = "git+ssh://olan-forge/fidgetingbits/nix-secrets.git";
      url = "path:///home/aa/dev/nix/config/nix-secrets";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    fidgeting-skills = {
      url = "git+ssh://olan-forge/fidgetingbits/skills.git?ref=main";
      flake = false;
    };

    fidgetingvim-git = {
      url = "github:fidgetingbits/neovim";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
      inputs.introdus.follows = "introdus";
      inputs.flake-parts.follows = "flake-parts";
      inputs.wrappers.follows = "wrappers";
    };

    fidgetingvim = {
      url = "path:///home/aa/dev/nix/config/neovim";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
      inputs.introdus.follows = "introdus";
      inputs.flake-parts.follows = "flake-parts";
      inputs.wrappers.follows = "wrappers";
    };

    introdus-git = {
      url = "git+ssh://git@codeberg.org/fidgetingbits/introdus?ref=aa";
    };

    introdus = {
      url = "path:///home/aa/dev/nix/config/introdus";
    };
    neovim-nightly-overlay = {
      url = "github:nix-community/neovim-nightly-overlay";
      # inputs.neovim-src.url = "github:neovim/neovim/89837bdd72a89cab69d3117021d087fce09c118d";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
  };
}
