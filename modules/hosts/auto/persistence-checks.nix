# Fails the build when a service keeps its data in a directory that is wiped on the next boot.
#
# Finds directories through StateDirectory and through any path under /var/lib and similar in a
# unit or its scripts. Units that come with a package can't be read at eval time, so the ones
# that keep state are listed in packagedState.
{
  config,
  lib,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.persistenceChecks;
  inherit (config) services;

  packagedState = {
    "/var/lib/AccountsService" = services.accounts-daemon.enable;
    "/var/lib/bluetooth" = config.hardware.bluetooth.enable;
    "/var/lib/boltd" = services.hardware.bolt.enable;
    "/var/lib/colord" = services.colord.enable;
    "/var/lib/fwupd" = services.fwupd.enable;
    "/var/lib/power-profiles-daemon" = services.power-profiles-daemon.enable;
    "/var/lib/systemd/timers" = lib.any (timer: timer.timerConfig.Persistent or false == true) (
      lib.attrValues config.systemd.timers
    );
    "/var/lib/tailscale" = services.tailscale.enable;
    "/var/lib/upower" = services.upower.enable;
  };

  isWithin = path: dir: path == dir || lib.hasPrefix "${lib.removeSuffix "/" dir}/" path;

  persisted = lib.concatMap (
    root: map (dir: dir.dirPath) root.directories ++ map (file: file.filePath) root.files
  ) (lib.attrValues config.environment.persistence);
  kept = persisted ++ lib.remove "/" (lib.attrNames config.fileSystems) ++ lib.attrNames cfg.ignore;
  isKept = path: lib.any (isWithin path) kept;

  words = value: lib.concatMap (lib.splitString " ") (map lib.toString (lib.toList value));

  # "foo:bar" also links bar to foo
  declaredDirs =
    base: option: service:
    let
      private = lib.optionalString (service.serviceConfig.DynamicUser or false == true) "private/";
    in
    words (service.serviceConfig.${option} or [ ])
    |> lib.remove ""
    |> map (dir: "${base}/${private}${lib.head (lib.splitString ":" dir)}");

  mentionedDirs =
    name: service:
    let
      text = lib.concatStringsSep "\n" [
        (config.systemd.units."${name}.service".text or "")
        service.script
        service.preStart
        service.postStart
      ];
      # With DynamicUser, /var/lib/foo is a link to /var/lib/private/foo
      resolve =
        path:
        if
          service.serviceConfig.DynamicUser or false == true && !lib.hasPrefix "/var/lib/private/" path
        then
          lib.replaceStrings [ "/var/lib/" ] [ "/var/lib/private/" ] path
        else
          path;
    in
    lib.split "(/(var/(lib|db|spool|opt|backup)|srv)/[A-Za-z0-9_.@+/-]+)" (
      lib.unsafeDiscardStringContext text
    )
    |> lib.filter lib.isList
    |> map (match: lib.removeSuffix "." (lib.removeSuffix "/" (lib.head match)))
    |> lib.unique
    |> lib.filter (path: !isKept path)
    |> map resolve;

  enabledServices = lib.filterAttrs (_: service: service.enable) config.systemd.services;

  lost =
    lib.concatLists (
      lib.mapAttrsToList (
        name: service:
        declaredDirs "/var/lib" "StateDirectory" service ++ mentionedDirs name service
        |> lib.filter (path: !isKept path)
        |> lib.unique
        |> map (path: {
          inherit path;
          service = name;
        })
      ) enabledServices
    )
    ++ (
      lib.attrNames (lib.filterAttrs (path: enabled: enabled && !isKept path) packagedState)
      |> map (path: {
        inherit path;
        service = "packaged unit";
      })
    );
  # Paths inside a directory that is listed already say nothing new
  lostByPath = lib.groupBy (entry: entry.path) lost;
  lostRoots = lib.filterAttrs (
    path: _: !lib.any (other: other != path && isWithin path other) (lib.attrNames lostByPath)
  ) lostByPath;

  # /var/lib/private/foo only holds data if a service with DynamicUser asks for foo
  privateDirs = lib.concatMap (
    service:
    lib.concatLists (
      lib.mapAttrsToList (option: base: declaredDirs base option service) {
        StateDirectory = "/var/lib";
        CacheDirectory = "/var/cache";
        LogsDirectory = "/var/log";
      }
    )
  ) (lib.attrValues enabledServices);
  unused = lib.filter (
    path:
    lib.match "/var/(lib|cache|log)/private/.+" path != null
    && !lib.any (dir: isWithin dir path || isWithin path dir) privateDirs
  ) persisted;

  list = lib.concatMapStrings (line: "\n  ${line}");
in
{
  options.${namespace}.persistenceChecks = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = config.introdus.impermanence.enable;
      defaultText = lib.literalExpression "config.introdus.impermanence.enable";
      description = "Check that the data of every service is persisted";
    };
    ignore = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      example = {
        "/var/lib/nginx" = "Temporary files";
      };
      description = "Directories that may be wiped on boot, and what is in them";
    };
  };

  config = lib.mkIf cfg.enable {
    ${namespace}.persistenceChecks.ignore = {
      "/var/lib/btrbk" = "ssh config, created on boot";
      "/var/lib/dhcpcd" = "DHCP leases";
      "/var/lib/dnsmasq" = "DHCP leases, only used for DNS";
      "/var/lib/dovecot" = "Compiled sieve scripts";
      "/var/lib/geoclue" = "Empty home directory";
      "/var/lib/ipp-usb" = "Port numbers of USB printers";
      "/var/lib/lastlog" = "Last login times";
      "/var/lib/nginx" = "Temporary files";
      "/var/lib/nut" = "PID files and sockets";
      "/var/lib/sddm" = "Last user and session";
      "/var/lib/systemd/linger" = "Set from users.users on every boot";
      "/var/spool/cups" = "Print jobs";
    }
    // lib.optionalAttrs (config.microvm.vms == { }) {
      "/var/lib/microvms" = "No VMs on this host";
    };

    assertions = [
      {
        assertion = lostRoots == { };
        message = ''
          These directories are wiped on every boot, but services keep data in them:${
            lib.mapAttrsToList (
              path: entries: "${path} (${lib.concatMapStringsSep ", " (entry: entry.service) entries})"
            ) lostRoots
            |> list
          }
          Add them to environment.persistence, or to ${namespace}.persistenceChecks.ignore if they can go.
          Once persisted, the directory starts out empty. To keep what is in it now, copy it to the same
          path under ${config.hostSpec.persistFolder} before rebuilding.
        '';
      }
      {
        assertion = unused == [ ];
        message = ''
          These directories are persisted, but no service with DynamicUser uses them, so its data is
          probably somewhere else:${list unused}
        '';
      }
    ];
  };
}
