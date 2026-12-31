{
  pkgs,
  config,
  lib,
  namespace,
  ...
}:
{
  options.${namespace}.printing.enable = lib.mkEnableOption "printing and printer discovery";

  config = lib.mkIf config.${namespace}.printing.enable {
    # Enable CUPS to print documents.
    services.printing = {
      enable = true;
      drivers = with pkgs; [
        postscript-lexmark
        lexmark-aex
      ];
    };

    # https://discourse.nixos.org/t/newly-announced-vulnerabilities-in-cups/52771
    #services.printing.browsed.enable = false;
    services.ipp-usb.enable = true;

    # For network printer discovery
    services.avahi = {
      enable = true;
      nssmdns4 = true;
      openFirewall = true;
    };

    environment = lib.optionalAttrs config.introdus.impermanence.enable {
      persistence = {
        # Printers and options set up through the CUPS web interface
        "${config.hostSpec.persistFolder}".directories = [ "/var/lib/cups" ];
      };
    };
  };
}
