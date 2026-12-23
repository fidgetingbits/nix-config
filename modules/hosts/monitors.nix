# You can monitor details using:
# - hyprland: hyprctl monitors
# - gnome: gdctl show

{
  config,
  lib,
  namespace,
  ...
}:
let
  monitors = config.${namespace}.monitors;
  profiles = config.${namespace}.monitorProfiles;
  invalidProfileOutputs =
    profiles
    |> lib.concatMap (
      profile:
      profile.outputs
      |> lib.filter (
        out:
        (out.monitor == null && out.criteria == null)
        || (out.monitor != null && !(monitors ? ${out.monitor}))
      )
      |> map (out: {
        profile = profile.name;
        inherit (out) monitor criteria;
      })
    );
in
{
  options.${namespace} = {
    monitors = lib.mkOption {
      description = "List of monitors for use by hyprland, kanshi, niri, etc";
      type = lib.types.attrsOf (
        lib.types.submodule (
          { name, ... }:
          {
            options = {
              name = lib.mkOption {
                type = lib.types.str;
                example = "DP-1";
                default = name;
              };
              criteria = lib.mkOption {
                type = lib.types.str;
                description = "Monitor match criteria for kanshi and niri (connector name or 'Make Model Serial').";
                example = "LG Electronics LG SDQHD 209NTNHCB495";
                default = name;
              };
              primary = lib.mkOption {
                type = lib.types.bool;
                default = false;
              };
              # FIXME: This should move somewhere more abstract that specifies per
              # monitor name, that's like a set of "layout" options?
              noBar = lib.mkOption {
                type = lib.types.bool;
                default = false;
              };
              width = lib.mkOption {
                type = lib.types.int;
                example = 1920;
              };
              height = lib.mkOption {
                type = lib.types.int;
                example = 1080;
              };
              refreshRate = lib.mkOption {
                type = lib.types.float;
                default = 60.0;
              };
              x = lib.mkOption {
                type = lib.types.int;
                default = 0;
              };
              y = lib.mkOption {
                type = lib.types.int;
                default = 0;
              };
              scale = lib.mkOption {
                type = lib.types.float;
                default = 1.0;
              };
              transform = lib.mkOption {
                type = lib.types.int;
                default = 0;
              };
              enabled = lib.mkOption {
                type = lib.types.bool;
                default = true;
              };
              workspace = lib.mkOption {
                type = lib.types.nullOr lib.types.str;
                description = "Defines a workspace that should persist on this monitor.";
                default = null;
              };
              vrr = lib.mkOption {
                type = lib.types.int;
                description = "Variable Refresh Rate aka Adaptive Sync aka AMD FreeSync.\nValues are oriented towards hyprland's vrr values which are:\n0 = off, 1 = on, 2 = fullscreen only\nhttps://wiki.hyprland.org/Configuring/Variables/#misc";
                default = 0;
              };

            };
          }
        )
      );
      default = { };
    };

    monitorProfiles = lib.mkOption {
      description = "Ordered list of monitor profiles for kanshi (first match wins). When empty, a single default profile is generated from monitors.";
      type = lib.types.listOf (
        lib.types.submodule {
          options = {
            name = lib.mkOption {
              type = lib.types.str;
              description = "Profile name in kanshi.";
              example = "docked";
            };
            outputs = lib.mkOption {
              type = lib.types.listOf (
                lib.types.submodule {
                  options = {
                    monitor = lib.mkOption {
                      type = lib.types.nullOr lib.types.str;
                      default = null;
                      description = "Key in config.${namespace}.monitors to inherit settings from.";
                    };
                    criteria = lib.mkOption {
                      type = lib.types.nullOr lib.types.str;
                      default = null;
                      description = "Explicit kanshi criteria (overrides monitor.criteria; supports '*' wildcard).";
                    };
                    enabled = lib.mkOption {
                      type = lib.types.nullOr lib.types.bool;
                      default = null;
                      description = "Override enabled state for this profile.";
                    };
                    width = lib.mkOption {
                      type = lib.types.nullOr lib.types.int;
                      default = null;
                      description = "Override width for this profile.";
                    };
                    height = lib.mkOption {
                      type = lib.types.nullOr lib.types.int;
                      default = null;
                      description = "Override height for this profile.";
                    };
                    refreshRate = lib.mkOption {
                      type = lib.types.nullOr lib.types.float;
                      default = null;
                      description = "Override refresh rate for this profile.";
                    };
                    x = lib.mkOption {
                      type = lib.types.nullOr lib.types.int;
                      default = null;
                      description = "Override logical x position for this profile.";
                    };
                    y = lib.mkOption {
                      type = lib.types.nullOr lib.types.int;
                      default = null;
                      description = "Override logical y position for this profile.";
                    };
                    scale = lib.mkOption {
                      type = lib.types.nullOr lib.types.float;
                      default = null;
                      description = "Override scale for this profile.";
                    };
                    transform = lib.mkOption {
                      type = lib.types.nullOr lib.types.int;
                      default = null;
                      description = "Override transform for this profile.";
                    };
                    vrr = lib.mkOption {
                      type = lib.types.nullOr lib.types.int;
                      default = null;
                      description = "Override VRR setting for this profile.";
                    };
                  };
                }
              );
              description = "Outputs matched and configured by this profile.";
            };
            applyWindowRules = lib.mkOption {
              type = lib.types.bool;
              default = false;
              description = "Run window placement rules via kanshi exec when this profile activates.";
            };
            exec = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
              description = "Extra commands run by kanshi when this profile activates.";
            };
          };
        }
      );
      default = [ ];
    };
  };

  config = {
    assertions = [
      {
        assertion = invalidProfileOutputs == [ ];
        message = "Every output in ${namespace}.monitorProfiles must reference an existing key in ${namespace}.monitors or set criteria.";
      }
    ];
  };
}
