{
  config,
  lib,
  namespace,
  ...
}:
{
  options.${namespace}.resolved.enable = lib.mkEnableOption "systemd-resolved";

  config = lib.mkIf config.${namespace}.resolved.enable {
    services.resolved = {
      enable = true;
      settings.Resolve = {
        LLMNR = "false"; # Prevent listening on 0.0.0.0:5355 as we don't need multicast DNS on LAN
        Domains = [
          # "${config.hostSpec.domain}"
          # "~."
        ];
        FallbackDNS = [
          "1.1.1.1"
          "8.8.8.8"
        ];
      };

      # FIXME: Fix fallbacks so it definitely goes through LAN dns first...
      #    fallbackDns = [
      #      # LibreDNS
      #      "116.202.176.26#dot.libredns.gr"
      #      # Cloudflare
      #      "1.1.1.1#one.one.one.one"
      #      "1.0.0.1#one.one.one.one"
      #    ];
      #dnsovertls = "true";
    };
  };
}
