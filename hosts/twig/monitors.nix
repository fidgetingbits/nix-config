{ namespace, ... }:
let
  monitors = {
    # Framework 13 internal display
    # Logical size at scale 2.0: 1440x960
    "eDP-1" = {
      width = 2880;
      height = 1920;
      refreshRate = 120.0;
      scale = 2.0;
      x = 0;
      y = 0;
    };

    #  ---------------   ----------------
    #  | dualup-left | + | dualup-right |
    #  ---------------   ----------------
    # LG DualUp left (USB-C, logical size at scale 1.25: 2048x2304)
    "dualup-left" = {
      criteria = "LG Electronics LG SDQHD 209NTNHCB495";
      width = 2560;
      height = 2880;
      refreshRate = 59.982;
      scale = 1.25;
      x = 0;
      y = 0;
      primary = true;
    };

    # LG DualUp right (USB-C, logical size at scale 1.25: 2048x2304)
    "dualup-right" = {
      criteria = "LG Electronics LG SDQHD 209NTPCCB456";
      width = 2560;
      height = 2880;
      refreshRate = 59.982;
      scale = 1.25;
      x = 2048;
      y = 0;
    };
  };
in
{
  ${namespace} = {
    inherit monitors;

    monitorProfiles = [
      {
        name = "docked";
        applyWindowRules = true;
        outputs = [
          {
            monitor = "eDP-1";
            enabled = false;
          }
          { monitor = "dualup-left"; }
          { monitor = "dualup-right"; }
        ];
      }
      {
        name = "roaming";
        outputs = [
          {
            monitor = "eDP-1";
            enabled = true;
          }
        ];
      }
      {
        name = "single-external";
        outputs = [
          {
            monitor = "eDP-1";
            enabled = true;
          }
          {
            criteria = "*";
            enabled = true;
          }
        ];
      }
    ];
  };
}
