# Umbriel, noctalia's own compositor, set up as a traditional desktop: windows
# overlap freely and have title bars with minimize, maximize and close buttons.
#
# Reference: https://docs.noctalia.dev/umbriel/
{
  config,
  lib,
  pkgs,
  osConfig,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.umbriel;
  inherit (osConfig.programs.umbriel) package;
  tomlFormat = pkgs.formats.toml { };

  once = action: {
    inherit action;
    repeat = false;
  };
  # Media keys keep working on the lock screen
  locked = action: {
    inherit action;
    allow_when_locked = true;
  };

  outputs =
    osConfig.${namespace}.monitors
    |> lib.mapAttrs' (
      _: m:
      lib.nameValuePair m.criteria {
        inherit (m) scale;
        mode = "${toString m.width}x${toString m.height}@${toString m.refreshRate}";
      }
    );

  workspaceBinds =
    lib.range 1 9
    |> map toString
    |> map (n: {
      "Mod+${n}" = "workspace-switch --index ${n}";
      "Mod+Shift+${n}" = "window-move-to-workspace --index ${n}";
    })
    |> lib.mergeAttrsList;

  # Follow the stylix theme
  colors =
    let
      c = config.lib.stylix.colors.withHashtag;
      buttons = {
        close = c.base08;
        maximize = c.base0B;
        minimize = c.base0A;
      };
    in
    {
      background = c.base00;
      text_primary = c.base05;
      text_muted = c.base04;
      accent_primary = c.base0D;
      accent_secondary = c.base0E;
      error = c.base08;
      warning = c.base0A;
      border = {
        focused = c.base0D;
        unfocused = c.base02;
      };
      title_bar = {
        background = c.base02;
        background_unfocused = c.base01;
        text = c.base05;
        text_unfocused = c.base04;
      }
      // buttons
      // lib.mapAttrs' (n: _: lib.nameValuePair "${n}_glyph" c.base00) buttons
      // lib.mapAttrs' (n: _: lib.nameValuePair "${n}_glyph_hover" c.base05) buttons;
    };
in
{
  options.${namespace}.umbriel = {
    enable = lib.mkEnableOption "umbriel config" // {
      default = config.${namespace}.desktop.enable && osConfig.hostSpec.defaultDesktop == "umbriel";
      defaultText = lib.literalExpression ''desktop.enable && hostSpec.defaultDesktop == "umbriel"'';
    };
    settings = lib.mkOption {
      inherit (tomlFormat) type;
      default = { };
      description = "Contents of umbriel's config.toml.";
    };
  };

  config = lib.mkIf cfg.enable {
    # Apps that draw their own title bar only show a close button by default
    dconf.settings."org/gnome/desktop/wm/preferences".button-layout = "appmenu:minimize,maximize,close";

    # Keep the taskbar in view, so minimized windows are easy to find
    programs.noctalia.settings.bar.tasks.smart_auto_hide = lib.mkForce false;

    # Check it here, since umbriel falls back to its default config on an error
    xdg.configFile."umbriel/config.toml".source =
      let
        file = tomlFormat.generate "umbriel-config.toml" cfg.settings;
      in
      pkgs.runCommandLocal "umbriel-config-checked.toml" { } ''
        export HOME=$TMPDIR XDG_RUNTIME_DIR=$TMPDIR
        ${lib.getExe package} config validate -c ${file}
        cp ${file} $out
      '';

    ${namespace}.umbriel.settings = {
      general = {
        # noctalia is started by systemd
        autostart = lib.mkDefault [ "firefox" ];
        show_cheatsheet = false;
        # Clicking a link or notification brings its window to the front
        focus_on_activate = true;
        # Sharp X11 apps on scaled outputs
        xwayland_native_resolution = true;
      };

      output = outputs;

      layout = {
        mode = "stacking";
        gap = 0;
        client_maximize = "edges";
        # Dragging to the sides or corners takes that half or quarter
        stacking.drop_zone_actions.top = "maximize";
      };

      appearance = {
        prefer_no_csd = true;
        corner_radius = 10;
        title_bar = {
          # "on" gives GTK apps a second bar on top of their own
          mode = "negotiated";
          height = 32;
          buttons = [
            "minimize"
            "maximize"
            "close"
          ];
          button_position = "right";
          button_glyph = "always";
        };
      };

      hot_corners = {
        # Alt+Tab for the mouse: stays open until a window is clicked
        top_left = {
          enabled = true;
          delay_ms = 250;
          action = "spawn noctalia msg window-switcher";
        };
        top_right = {
          enabled = true;
          delay_ms = 250;
          action = "spawn noctalia msg panel-toggle launcher";
        };
        # Every open window side by side, with the workspaces above
        bottom_right = {
          enabled = true;
          delay_ms = 250;
          action = "overview-toggle spread";
        };
      };

      input = {
        keyboard = {
          repeat_delay = 250;
          repeat_rate = 30;
          numlock_toggle = true;
        };
        touchpad = {
          tap = true;
          natural_scroll = true;
          disable_while_typing = true;
        };
        mouse.accel_profile = "flat";
      };

      # Same keys as the niri config where both have the action
      keybinds = workspaceBinds // {
        "Mod+Slash" = once "cheatsheet-toggle";

        # noctalia
        "Mod" = "spawn noctalia msg panel-toggle launcher";
        "Mod+Space" = once "spawn noctalia msg panel-toggle launcher";
        "Mod+E" = once "spawn noctalia msg panel-toggle session";
        "Mod+P" = once "spawn noctalia msg panel-toggle clipboard";
        "Mod+Comma" = once "spawn noctalia msg settings-toggle";
        "Mod+Ctrl+X" = once "spawn noctalia msg session lock";

        # Windows
        "Alt+F4" = once "window-close";
        "Mod+Shift+Q" = once "window-close";
        "Alt+Tab" = "spawn noctalia msg window-switcher hold";
        "Alt+Shift+Tab" = "spawn noctalia msg window-switcher hold reverse";
        "Mod+Tab" = once "overview-toggle";
        "Mod+O" = once "overview-toggle";
        "Mod+D" = once "workspace-toggle-show-desktop";
        "Mod+F" = once "window-toggle-fullscreen";
        "Mod+Up" = once "window-toggle-maximize-to-edges";
        "Mod+Down" = once "window-minimize";
        "Mod+Shift+Down" = once "window-restore-minimized";
        "Mod+Left" = once "window-set-region left";
        "Mod+Right" = once "window-set-region right";
        "Mod+Apostrophe" = once "window-center";

        # Apps
        "Mod+Return" = once "spawn ghostty";
        "Mod+Shift+Return" = once "spawn ghostty";
        "Mod+Shift+B" = once "spawn firefox";

        "Print" = once "spawn noctalia msg screenshot-region";
        "Mod+Shift+P" = once "spawn noctalia msg screenshot-region";
        "Shift+Print" = once "spawn noctalia msg screenshot-fullscreen all";
        "Ctrl+Print" = once "spawn noctalia msg screenshot-window";

        "XF86AudioRaiseVolume" = locked "spawn noctalia msg volume-up";
        "XF86AudioLowerVolume" = locked "spawn noctalia msg volume-down";
        "XF86AudioMute" = locked "spawn noctalia msg volume-mute" // {
          repeat = false;
        };
        "XF86AudioMicMute" = locked "spawn noctalia msg mic-mute" // {
          repeat = false;
        };
        "XF86AudioPlay" = locked "spawn noctalia msg media toggle" // {
          repeat = false;
        };
        "XF86AudioStop" = locked "spawn noctalia msg media pause" // {
          repeat = false;
        };
        "XF86AudioNext" = locked "spawn noctalia msg media next";
        "XF86AudioPrev" = locked "spawn noctalia msg media previous";
        "XF86MonBrightnessUp" = locked "spawn noctalia msg brightness-up";
        "XF86MonBrightnessDown" = locked "spawn noctalia msg brightness-down";
      };

      window_rule = [
        {
          match.app_id = "^dev.noctalia.Noctalia$";
          default_floating_size_px = {
            width = 1020;
            height = 900;
          };
        }
        {
          match.title = "^(Picture-in-Picture|Picture in picture)$";
          default_pinned = true;
          default_position = {
            x = 20;
            y = 20;
            anchor = "bottom_right";
          };
        }
      ];

      layer_rule = [
        {
          match.namespace = "^noctalia-(notification|dock|panel|attached-panel|osd)$";
          blur_optimized = false;
        }
      ];
    }
    // lib.optionalAttrs osConfig.hostSpec.isAutoStyled { inherit colors; };
  };
}
