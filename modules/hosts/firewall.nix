# As NixOS doesn't provide a way to do more granular firewall rules, this provides a way to do so.
# Any time you enable a service, rather than specifying the port is allowed, instead you specify the port and a list of
# IPs you want to accept connections from
{
  config,
  lib,
  namespace,
  ...
}:

let
  cfg = config.${namespace}.networking.granularFirewall;
  inherit (lib) types;
  # FIXME(firewall): Should we specify the interfaces?
  portConfigType = types.submodule {
    options = {
      protocol = lib.mkOption {
        type = types.enum [
          "tcp"
          "udp"
        ];
        default = "tcp";
        description = "Protocol to restrict";
      };
      ports = lib.mkOption {
        type = types.listOf types.port;
        description = "Port numbers to restrict to specified hosts only";
      };
      # FIXME: Make this a subtype for IP, name, mac, etc
      hosts = lib.mkOption {
        # Entries are host attrsets from hostSpec.networking (anything with an
        # `ip`).
        type = types.listOf (
          types.addCheck (types.attrsOf types.anything) (h: h ? ip)
          // {
            description = "attribute set with an ip attribute";
          }
        );
        default = [ ];
        description = "List of IP addresses or subnets allowed to access this port";
      };
      serviceName = lib.mkOption {
        type = types.str;
        default = "Unknown";
        description = "Name of the service to restrict";
      };
    };
  };
in
{
  options.${namespace}.networking.granularFirewall = {
    enable = lib.mkEnableOption "Enable granular firewall rules";
    allowedRules = lib.mkOption {
      type = types.attrsOf portConfigType;
      default = { };
      description = "Set of ports and IPs to allow connections from";
    };
  };
  config = lib.mkIf cfg.enable {
    networking.firewall.extraInputRules = lib.concatStringsSep "\n" (
      lib.mapAttrsToList (
        serviceName: rule:
        let
          ipList = "{ ${lib.concatStringsSep ", " (map (h: h.ip) rule.hosts)} }";
          portList = "{ ${lib.concatStringsSep ", " (map toString (lib.unique rule.ports))} }";
        in
        ''
          ip saddr ${ipList} ${rule.protocol} dport ${portList} accept comment "Allow ${rule.serviceName}"
          ${rule.protocol} dport ${portList} drop comment "Deny others to ${rule.serviceName}"
        ''
      ) cfg.allowedRules
    );
  };
}
