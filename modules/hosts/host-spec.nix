# Specifications For Differentiating Hosts
#
# These add to the hostSpec options that introdus declares for its own modules, see
# modules/nixos/host-spec.nix there.
{
  config,
  lib,
  inputs,
  ...
}:
{
  options.hostSpec = lib.mkOption {
    type = lib.types.submodule {
      freeformType = with lib.types; attrsOf str;

      options = {
        # Data variables that don't dictate configuration settings
        primaryDesktopUsername = lib.mkOption {
          type = lib.types.str;
          description = "The primary desktop user on the host";
          default = config.hostSpec.primaryUsername;
        };
        hostName = lib.mkOption {
          type = lib.types.str;
          description = "The hostname of the host";
        };
        work = lib.mkOption {
          default = { };
          type = lib.types.attrsOf lib.types.anything;
          description = "An attribute set of work-related information if isWork is true";
        };
        networking = lib.mkOption {
          default = { };
          type = lib.types.attrsOf lib.types.anything;
          description = "An attribute set of networking information";
        };
        useRemoteUnlock = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Indicate a host whose LUKS disk can be unlocked over ssh at boot";
        };
        wifi = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Used to indicate if a host has wifi";
        };
        domain = lib.mkOption {
          type = lib.types.str;
          default = "local"; # Need a default for the installer
          description = "The domain of the host";
        };
        # FIXME: This isn't great for multi-user systems
        home = lib.mkOption {
          type = lib.types.str;
          description = "The home directory of the user";
          default = "/home/${config.hostSpec.primaryUsername}";
        };
        # Configuration Settings
        isProduction = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Indicate a production host";
        };
        isServer = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Indicate a server host";
        };
        isDesktop = lib.mkOption {
          type = lib.types.bool;
          default = !config.hostSpec.isServer;
          description = "Indicate a systeming using a desktop environment";
        };
        useAgents = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Indicate a host will use public model agent tokens";
        };
        isIntrodusDev = lib.mkOption {
          type = lib.types.bool;
          default = config.hostSpec.isDevelopment;
          description = "Indicate a host used for introdus development";
        };

        isRoaming = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Used to indicate a roaming host for wireless, battery use, etc";
        };
        isRemote = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Used to indicate a host that is remotely managed";
        };
        isLocal = lib.mkOption {
          type = lib.types.bool;
          default = !config.hostSpec.isRemote;
          description = "Used to indicate a host that is locally managed";
        };
        isAdmin = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Used to indicate a host that is used to admin other systems";
        };
        voiceCoding = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Indicate a host that uses voice coding";
        };
        theme = lib.mkOption {
          type = lib.types.str;
          #default = "dracula";
          default = "catppuccin-mocha";
          description = "The theme to use for the host (stylix, vscode, neovim, etc)";
        };
        useAtticCache = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Indicate a host that uses LAN atticd for caching";
        };
        useLanBuildServers = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Whether nix uses the LAN's build machines and atticd cache, on hosts that
            have distributed-builds or useAtticCache enabled, and the regional mirror
            of cache.nixos.org
          '';
        };
        wallpaper = lib.mkOption {
          type = lib.types.path;
          default = "${inputs.nix-assets}/images/wallpapers/jigglypuff.webp";
          description = "Path to wallpaper to use for system";
        };
        useWayland = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Indicate a host that uses Wayland";
        };
        defaultDesktop = lib.mkOption {
          type = lib.types.str;
          default = "gnome";
          description = "The default desktop environment to use on the host";
        };
        # This is needed because nix.nix uses timeZone in both nixos and home context, the latter of which doesnt' have access to time.timeZone
        timeZone = lib.mkOption {
          type = lib.types.str;
          default = "Asia/Taipei";
          description = "Timezone the system is in";
        };
        isAMDGpu = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Indicate system has a AMD GPUs";
        };
        useRocm = lib.mkOption {
          type = lib.types.bool;
          default = config.hostSpec.isAMDGpu;
          description = "On systems with AMD GPUs indicates if we should use rocm or vulkan";
        };
        rocmTarget = lib.mkOption {
          type = lib.types.str;
          example = "gfx1201";
          description = "AMD GPU target name";
        };
      };
    };
  };

  config = {
    # FIXME: Add an assertion that the wifi category has a corresponding wifi.<cat>.yaml file in nix-secrets/sops/
    assertions = [
      {
        assertion = config.hostSpec.isWork -> config.hostSpec.work != null;
        message = "isWork is true but no work attribute set is provided";
      }
    ];
  };
}
