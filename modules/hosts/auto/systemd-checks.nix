# Check every systemd unit during evaluation with systemd.nix, using the systemd
# version the host runs. systemd itself only logs unknown directives and bad values,
# then runs the unit without them.
#
# Covers system, user, initrd and home-manager units, including the ones from nixpkgs.
{
  config,
  options,
  inputs,
  lib,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.systemdChecks;

  systemdVersion = lib.toInt (lib.versions.major config.systemd.package.version);
  systemdLib = import "${inputs.systemd-nix}/lib" { inherit lib; };
  isSupported = lib.elem systemdVersion systemdLib.supportedVersions;
  checker = systemdLib.forVersion systemdVersion;

  # What a unit file has to set to be complete. A NixOS unit without any of these
  # only adds settings to a unit that a package ships.
  startDirectives = {
    service = [
      "ExecStart"
      "ExecStop"
    ];
    socket = [
      "ListenStream"
      "ListenDatagram"
      "ListenSequentialPacket"
      "ListenFIFO"
      "ListenNetlink"
      "ListenSpecial"
      "ListenMessageQueue"
      "ListenUSBFunction"
    ];
    timer = [
      "OnCalendar"
      "OnActiveSec"
      "OnBootSec"
      "OnStartupSec"
      "OnUnitActiveSec"
      "OnUnitInactiveSec"
      "OnClockChange"
      "OnTimezoneChange"
    ];
    path = [
      "PathExists"
      "PathExistsGlob"
      "PathChanged"
      "PathModified"
      "DirectoryNotEmpty"
    ];
  };
  unitType = name: lib.last (lib.splitString "." name);
  isComplete =
    name: settings:
    let
      type = unitType name;
    in
    !(startDirectives ? ${type})
    || lib.any (d: lib.any (section: section ? ${d}) (lib.attrValues settings)) startDirectives.${type};

  # Unit file text to { Section.Directive = [ values ]; }
  parseUnit =
    text:
    let
      lines = lib.splitString "\n" (
        lib.replaceStrings [ "\\\n" ] [ " " ] (lib.strings.unsafeDiscardStringContext text)
      );
      addLine =
        { section, settings }:
        line:
        let
          header = lib.match "\\[(.*)]" line;
          directive = lib.match "([^=#;]+)=(.*)" line;
          name = lib.trim (lib.head directive);
          values = settings.${section}.${name} or [ ];
        in
        if header != null then
          {
            section = lib.head header;
            settings = {
              ${lib.head header} = { };
            }
            // settings;
          }
        else if directive == null then
          { inherit section settings; }
        else
          {
            inherit section;
            settings = settings // {
              ${section} = settings.${section} // {
                ${name} = values ++ [ (lib.trim (lib.last directive)) ];
              };
            };
          };
    in
    (lib.foldl' addLine {
      section = null;
      settings = { };
    } lines).settings;

  checkNixosUnits =
    scope: units:
    lib.mapAttrsToList (
      name: unit:
      let
        settings = parseUnit unit.text;
        check =
          if unit.overrideStrategy != "asDropin" && isComplete name settings then
            checker.checkUnit
          else
            checker.checkDropIn;
      in
      {
        inherit scope name;
        inherit (check name settings) errors warnings;
      }
    ) (lib.filterAttrs (_: unit: unit.enable && unit.text != null) units);

  # home-manager already uses { Section.Directive = value; }, and leaves out nulls and
  # empty lists when it writes the unit
  checkHomeUnits =
    user: home:
    lib.concatMap
      (
        type:
        lib.mapAttrsToList (
          name: unit:
          let
            settings = lib.mapAttrs (_: lib.filterAttrs (_: value: value != null && value != [ ])) unit;
          in
          {
            scope = "home-manager user ${user}";
            name = "${name}.${type}";
            inherit
              (checker.checkUnit "${name}.${type}" (lib.filterAttrs (_: section: section != { }) settings))
              errors
              warnings
              ;
          }
        ) home.systemd.user."${type}s"
      )
      [
        "service"
        "socket"
        "timer"
        "path"
        "target"
        "slice"
        "mount"
        "automount"
      ];

  checked =
    checkNixosUnits "system" config.systemd.units
    ++ checkNixosUnits "user" config.systemd.user.units
    ++ checkNixosUnits "initrd" config.boot.initrd.systemd.units
    ++ lib.concatLists (lib.mapAttrsToList checkHomeUnits (config.home-manager.users or { }));

  # The files that define a unit, to tell our mistakes from nixpkgs' ones
  definedIn =
    { scope, name, ... }:
    let
      type = "${unitType name}s";
      units =
        {
          system = options.systemd;
          user = options.systemd.user;
          initrd = options.boot.initrd.systemd;
        }
        .${scope} or { };
      files = map (d: lib.toString d.file) (
        lib.filter (d: d.value ? ${lib.removeSuffix ".${unitType name}" name}) (
          units.${type}.definitionsWithLocations or [ ]
        )
      );
    in
    lib.optionalString (
      files != [ ]
    ) " (unit defined in ${lib.concatStringsSep ", " (lib.unique files)})";

  problems =
    kind:
    lib.concatMap (
      unit:
      let
        isIgnored = message: lib.any (d: lib.hasInfix "] ${d}=" message) (cfg.ignore.${unit.name} or [ ]);
      in
      map (message: "${unit.scope} unit ${unit.name}: ${message}${definedIn unit}") (
        lib.filter (message: !isIgnored message) unit.${kind}
      )
    ) checked;
in
{
  options.${namespace}.systemdChecks = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Fail evaluation if a systemd unit has an unknown directive or an invalid value";
    };
    ignore = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.str);
      default = { };
      example = {
        "docuseal.service" = [ "EnvironmentFile" ];
      };
      description = "Directives not to check, by unit name. For mistakes in units we don't control.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = lib.optionals isSupported (
      map (message: {
        assertion = false;
        inherit message;
      }) (problems "errors")
    );
    warnings =
      if isSupported then
        problems "warnings"
      else
        [
          "systemd units are not checked: the systemd-nix input doesn't know systemd ${lib.toString systemdVersion} yet, update it"
        ];
  };
}
