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
            });
        }
      );
      secrets = nix-secrets.mkSecrets nixpkgs customLib;

      mkHost = host: isDarwin: extraSpecialArgs: extraModules: {
        ${host} =
          let
            func = if isDarwin then inputs.nix-darwin.lib.darwinSystem else lib.nixosSystem;
            systemFunc = func;
            # Propagate lib.custom into hm
            # see: https://github.com/nix-community/home-manager/pull/3454
          in
          systemFunc {
            specialArgs = rec {
              inherit
                inputs
                outputs
                namespace
                secrets
                ;
              lib = customLib;
              inherit isDarwin;
            }
            // extraSpecialArgs; # Allow extra inputs to be added without needing a separate name
            modules = [
              ./hosts/${if isDarwin then "darwin" else "nixos"}/${host}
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
          # FIXME:This should merge with the above specialArgs
          specialArgs = {
            inherit
              inputs
              outputs
              namespace
              secrets
              ;
            lib = customLib;
            isDarwin = false;
          };
          modules = lib.flatten (
            [
              # FIXME: See if we can lift this from elsewhere now that we aren't standalone
              {
                nixpkgs.overlays = [
                  (final: prev: {
                    unstable = import inputs.nixpkgs-unstable {
                      system = final.stdenv.hostPlatform.system;
                      config.allowUnfree = true;
                    };
                  })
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
                "modules/hosts/common/host-spec.nix"
                "modules/hosts/nixos/disks.nix"
                # FIXME: verify this gets auto-loaded
                # "modules/hosts/nixos/impermanence"

                "hosts/nixos/${host}/host-spec.nix"
                "hosts/nixos/${host}/disks.nix"
                # FIXME: Need to add network if it exists?

                "hosts/common/optional/minimal-configuration.nix"
              ])
            ++ lib.optional (lib.pathExists ./hosts/nixos/${host}/core.nix) (
              customLib.custom.relativeToRoot "hosts/nixos/${host}/core.nix"
            )
            ++ lib.optional (lib.pathExists ./hosts/nixos/${host}/facter.json) [
              inputs.nixos-facter-modules.nixosModules.facter
              {
                config.facter.reportPath = customLib.custom.relativeToRoot "hosts/nixos/${host}/facter.json";
              }
            ]
          );
        };
      };

      mkHostConfigs =
        hosts: isDarwin:
        lib.foldl (acc: set: acc // set) { } (
          (lib.map (host: mkHost host isDarwin { } [ ]) hosts)
          ++ (lib.map mkMinimalHost (lib.filter (h: h != "iso") hosts))
        );
      readHosts = folder: lib.attrNames (lib.readDir ./hosts/${folder});
    in
    flake-parts.lib.mkFlake { inherit inputs; } {
      flake = {
        overlays = import ./overlays {
          inherit inputs lib secrets;
        };
        lib = {
          inherit mkHost customLib secrets;
        };
        nixosConfigurations = mkHostConfigs (readHosts "nixos") false;
        darwinConfigurations = mkHostConfigs (readHosts "darwin") true;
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
          checks = import ./checks {
            inherit
              inputs
              pkgs
              system
              lib
              formatter
              ;
          };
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

    home-manager-unstable = {
      url = "github:nix-community/home-manager/master";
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
    # TUI for local option searching
    nix-options-search = {
      url = "github:madsbv/nix-options-search";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    # Voice dictation. Allows using rocm builds not in nixpkgs
    voxtype = {
      # url = "github:peteonrails/voxtype/v1.2.2";
      url = "github:fidgetingbits/voxtype";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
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

    # Allows most third-party vscode extensions
    nix-vscode-extensions = {
      url = "github:nix-community/nix-vscode-extensions";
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
    firefox2nix = {
      url = "git+https://git.sr.ht/~rycee/mozilla-addons-to-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    talon-nix = {
      url = "github:fidgetingbits/talon-nix?ref=overrides";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    noctalia = {
      url = "github:noctalia-dev/noctalia";
      # 2026-11-05: gcc was incompatible with building 5.4.1, so swapped to unstable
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

    omp-nix = {
      url = "github:can1357/oh-my-pi?ref=v18.13.1";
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
    luciole = {
      url = "github:noctalia-dev/luciole";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
  };
}
