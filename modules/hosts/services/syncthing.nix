{
  lib,
  config,
  namespace,
  secrets,
  ...
}:
let
  time = lib.custom.time;
  homeDirectory = config.hostSpec.home;
  firewallCfg = config.${namespace}.networking.granularFirewall;

  desktops = [
    "onyx"
    "oedo"
    "ossa"
  ];
  mobiles = [
    "opia"
  ];
  devices = desktops ++ mobiles;
  deviceIds =
    devices
    |> lib.map (device: {
      ${device}.id = secrets.syncthing.${device};
    })
    |> lib.attrsets.mergeAttrsList;

  hosts = lib.map (d: secrets.networking.subnets.o-lan.hosts.${d}) devices;

  # Syncthing ports: 8384 for remote access to GUI
  # 22000 TCP and/or UDP for sync traffic
  # 21027/UDP for discovery
  # source: https://docs.syncthing.net/users/firewall.html
  ports = config.hostSpec.networking.ports;

  granularFirewallRules = lib.mkIf firewallCfg.enable {
    ${namespace}.networking.granularFirewall.allowedRules = {
      syncthing-tcp = {
        protocol = "tcp";
        ports = [ ports.tcp.syncthing.sync ];
        inherit hosts;
      };
      syncthing-udp = {
        protocol = "udp";
        ports = [
          ports.udp.syncthing.sync
          ports.udp.syncthing.discovery
        ];
        inherit hosts;
      };
    };
  };
  regularFirewallRules = lib.mkIf (firewallCfg.enable == false) {
    networking.firewall.allowedTCPPorts = [ ports.tcp.syncthing.sync ];
    networking.firewall.allowedUDPPorts = [
      ports.udp.syncthing.sync
      ports.udp.syncthing.discovery
    ];
  };
in
{
  options.${namespace}.services.syncthing.enable = lib.mkEnableOption "syncthing between my devices";

  config = lib.mkIf config.${namespace}.services.syncthing.enable (
    lib.mkMerge [
      {
        services = {
          syncthing = {
            enable = true;
            user = config.hostSpec.primaryUsername;
            # inherit (config.users.users.${config.hostSpec.primaryUsername}) group;
            overrideDevices = true;
            overrideFolders = true;
            dataDir = "${homeDirectory}/sync/"; # synced folders
            configDir = "${homeDirectory}/.config/syncthing"; # settings and keys
            guiAddress = "127.0.0.1:${toString ports.tcp.syncthing.gui}";
            relay.enable = false; # Don't start the local relay service
            key = config.sops.secrets."keys/syncthing/key".path;
            cert = config.sops.secrets."keys/syncthing/cert".path;

            # https://docs.syncthing.net/users/config.html#config-option-options
            settings = {
              options = {
                globalAnnounceEnabled = false;
                # localAnnounceEnabled = false;
                urAccepted = -1; # Don't send anonymous stats
                # Don't use public relay. Change this if we setup our own
                relaysEnabled = false;
              };
              devices = deviceIds;

              folders =
                let
                  # See https://wes.today/nixos-syncthing/
                  versioning = {
                    type = "staggered";
                    params = {
                      cleanInterval = "${toString (time.hours 1)}";
                      maxAge = "${toString (time.days 180)}";
                    };
                  };
                  ignorePatterns = [
                    ".git"
                    ".keep"
                  ];
                  # Avoid conflicts. FIXME: Need a better way to deal with this
                  restrictedType = if config.networking.hostName == "oedo" then "sendonly" else "receiveonly";
                in
                {
                  images = {
                    path = "${homeDirectory}/images/";
                    devices = desktops;
                    type = restrictedType;
                    inherit versioning ignorePatterns;
                  };
                  wiki = {
                    path = "${homeDirectory}/wiki/";
                    devices = desktops ++ mobiles;
                    type = "sendreceive";
                    inherit versioning ignorePatterns;
                  };
                };
            };
          };
        };
        sops.secrets =
          let
            inherit (config.users.users.${config.hostSpec.primaryUsername}) name group;
          in
          {
            "keys/syncthing/cert" = {
              owner = name;
              inherit group;
              mode = "0400";
            };
            "keys/syncthing/key" = {
              owner = name;
              inherit group;
              mode = "0400";
            };
          };

        ${namespace}.services.per-network-services.trustedNetworkServices = [ "syncthing" ];
      }
      granularFirewallRules
      regularFirewallRules
    ]
  );
}
