{
  config,
  osConfig,
  lib,
  namespace,
  ...
}:
let
  monitors = osConfig.${namespace}.monitors or { };
  profiles = osConfig.${namespace}.monitorProfiles or [ ];
  niriCfg = config.${namespace}.niri;
  isNiri = lib.hasPrefix "niri" osConfig.hostSpec.defaultDesktop;

  transformMap = {
    "0" = "normal";
    "1" = "90";
    "2" = "180";
    "3" = "270";
    "4" = "flipped";
    "5" = "flipped-90";
    "6" = "flipped-180";
    "7" = "flipped-270";
  };

  mkOutput =
    {
      criteria,
      enabled ? true,
      width ? null,
      height ? null,
      refreshRate ? null,
      scale ? null,
      x ? null,
      y ? null,
      vrr ? 0,
      transform ? 0,
    }:
    if !enabled then
      {
        inherit criteria;
        status = "disable";
      }
    else
      {
        inherit criteria;
        status = "enable";
      }
      // lib.optionalAttrs (width != null && height != null) {
        mode =
          if refreshRate != null then
            "${toString width}x${toString height}@${toString refreshRate}Hz"
          else
            "${toString width}x${toString height}";
      }
      // lib.optionalAttrs (scale != null) {
        inherit scale;
      }
      // lib.optionalAttrs (x != null && y != null) {
        position = "${toString x},${toString y}";
      }
      // lib.optionalAttrs (vrr != 0) {
        adaptiveSync = true;
      }
      // lib.optionalAttrs (transform != 0) {
        transform = transformMap.${toString transform};
      };

  resolveProfileOutput =
    out:
    let
      base = if out.monitor != null then monitors.${out.monitor} else { };
      pick =
        attr: fallback:
        if out.${attr} != null then
          out.${attr}
        else if base ? ${attr} then
          base.${attr}
        else
          fallback;
    in
    mkOutput {
      criteria = pick "criteria" null;
      enabled = pick "enabled" true;
      width = pick "width" null;
      height = pick "height" null;
      refreshRate = pick "refreshRate" null;
      scale = pick "scale" null;
      x = pick "x" null;
      y = pick "y" null;
      vrr = pick "vrr" 0;
      transform = pick "transform" 0;
    };

  mkProfile =
    profile:
    let
      windowRuleExec = lib.optional (
        profile.applyWindowRules && isNiri && niriCfg.windowPlacementRules != [ ]
      ) (lib.getExe niriCfg.applyWindowRulesPackage);
      execList = windowRuleExec ++ profile.exec;
    in
    {
      profile = {
        inherit (profile) name;
        outputs = map resolveProfileOutput profile.outputs;
      }
      // lib.optionalAttrs (execList != [ ]) {
        exec = execList;
      };
    };

  defaultProfile = {
    profile = {
      name = "default";
      outputs =
        monitors
        |> lib.mapAttrsToList (
          _: value:
          mkOutput {
            inherit (value)
              criteria
              enabled
              width
              height
              refreshRate
              scale
              x
              y
              vrr
              transform
              ;
          }
        );
    };
  };
in
{
  config = lib.mkIf config.${namespace}.desktop.enable {
    services.kanshi = {
      enable = true;
      settings = if profiles != [ ] then map mkProfile profiles else [ defaultProfile ];
    };
  };
}
