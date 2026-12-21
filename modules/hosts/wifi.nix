# Module to manage sets of wifi access points.
#
# This file loosely uses the term WLAN to refer to a set of access point names. In
# some cases this will be an actual set of Access Points on the same Wireless
# LAN, however it is also used as a catchall for unrelated access points, like
# in the roaming case, which would be the set of all untrusted access points
# that a laptop might connect to.
#
# Note that for now my approach is to drop an nmconnection entry into sops
# secrets and link the file, but something like ensureConnections or
# ensureProfiles would be better if I can use sops-nix to template in a way
# that both the connection names and passwords are hidden. The nmconnection
# approach is "easier" because I can manually connect with NetworkManager
# and then quickly copy the whole file (minus the interface) elsewhere.
#
# This assumes your sops files have a structure:
# wifi:
#   ap1: secret
#   ap2: secret
# ...
# As we read out the ap entries under wifi using readSectionKeys below
{
  inputs,
  lib,
  config,
  pkgs,
  ...
}:
let
  sopsFolder = (lib.toString inputs.nix-secrets) + "/sops";
  cfg = config.wifi;

  # Collect the key names of the top-level sections of a small YAML subset:
  #   section:            <- unindented, becomes a list of key names
  #       key: value      <- indented entries; values are discarded
  readSectionKeys =
    yaml:
    let
      step =
        {
          section ? null,
          sections ? { },
        }:
        line:
        let
          top = lib.match "([^ :#]+):[ \t]*(#.*)?" line;
          entry = lib.match "[ \t]+([^ :#]+):.*" line;
        in
        if top != null then
          {
            section = lib.head top;
            sections = sections // {
              ${lib.head top} = sections.${lib.head top} or [ ];
            };
          }
        else if section != null && entry != null then
          {
            inherit section;
            sections = sections // {
              ${section} = sections.${section} ++ [ (lib.head entry) ];
            };
          }
        else
          { inherit section sections; };
    in
    (lib.foldl step { } (lib.splitString "\n" yaml)).sections;

  readAPNames = file: (readSectionKeys (lib.readFile (sopsFolder + "/${file}"))).wifi or [ ];

  # The WLAN name 'foo' part of a file name such as 'wifi.foo.yaml'
  getWLAN = f: lib.elemAt (lib.splitString "." f) 1;
  isWLANUsed = f: lib.elem (getWLAN f) cfg.wlans;

  allWLANFiles =
    lib.readDir sopsFolder
    |> lib.attrNames
    |> lib.filter (name: lib.match "wifi\..*\.yaml" name != null);

  allWLANs = allWLANFiles |> map getWLAN;

  # Return a list of all WLAN secret files applicable to the system
  filteredWLANFiles = allWLANFiles |> lib.filter (name: cfg.roaming || (isWLANUsed name));

  # Create the nmconnection entry used by NetworkManager
  connectionEntry = wlan: name: {
    "wifi/${name}" = {
      sopsFile = "${sopsFolder}/wifi.${wlan}.yaml";
      owner = "root";
      group = "root";
      mode = "0600";
      path = "/etc/NetworkManager/system-connections/${name}.nmconnection";
    };
  };

  # Generate NetworkManager nmconnection files for all applicable WLANs
  genWifiConnections =
    filteredWLANFiles
    |> map (
      file:
      readAPNames file
      # nixfmt hack to not merge |> lines
      |> lib.filter (name: name != "")
      |> map (name: connectionEntry (getWLAN file) name)
    )
    |> lib.concatLists
    |> lib.mergeAttrsList;
in
{
  options = {
    wifi = {
      enable = lib.mkEnableOption "Wireless LAN Management";
      roaming = lib.mkOption {
        type = lib.types.bool;
        default = false;
        example = true;
        description = "Indicates a host that moves between locations and should get all wifi networks configured. Using config.wifi.wlans is not required if this value is true.";
      };
      wlans = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [
          "home"
          "work"
        ];
        description = ''
          The set of WLANs the system will have configured for NetworkManager use.

          Set 'config.wifi.roaming = true;' to use all.

          An age key will need to be configured for every WLAN's wifi.*.yaml secret file in nix-secrets.'';
      };
      disableWhenWired = lib.mkOption {
        type = lib.types.bool;
        default = false;
        example = true;
        description = "";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    # https://community.frame.work/t/framework-nixos-linux-users-self-help/31426/77
    # Set this for any wifi host, even though it's possibly specific to mediatek drivers only
    boot.extraModprobeConfig = ''
      options cfg80211 ieee80211_regdom="TW"
    '';

    sops.secrets = genWifiConnections;

    # sops-nix won't clean up old nmconnection files, so this removes any dead links
    # from /etc/NetworkManager/system-connections/ that may be left over from wlan changes
    # or other testing
    system.activationScripts.dead-wifi-cleanup =
      let
        find = lib.getExe' pkgs.findutils "find";
        rm = lib.getExe' pkgs.coreutils "rm";
      in
      {
        deps = [ "setupSecrets" ]; # sops dependency
        # With -L, -type l only matches symlinks whose target is gone
        text = ''
          dir=/etc/NetworkManager/system-connections
          if [ -d "$dir" ]; then
            ${find} -L "$dir" -mindepth 1 -maxdepth 1 -type l -exec ${rm} {} +
          fi
        '';
      };

    networking.networkmanager.dispatcherScripts = lib.optionals cfg.disableWhenWired [
      {
        type = "basic";
        source =
          pkgs.writeText "disable-wireless-when-wired" # sh
            ''
              IFACE=$1
              ACTION=$2
              nmcli=${pkgs.networkmanager}/bin/nmcli

              case ''${IFACE} in
                  eth*|en*)
                      case ''${ACTION} in
                          up)
                              logger "disabling wifi radio"
                              $nmcli radio wifi off
                              ;;
                          down)
                              logger "enabling wifi radio"
                              $nmcli radio wifi on
                              ;;
                      esac
                      ;;
              esac
            '';
      }
    ];
    assertions = [
      {
        assertion = cfg.roaming || lib.length cfg.wlans != 0;
        message = "config.wifi.roaming must be true or config.wifi.wlans should be set to one of:\n  ${toString allWLANs}";
      }
    ];
  };
}
