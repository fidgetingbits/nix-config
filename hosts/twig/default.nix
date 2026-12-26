{
  inputs,
  lib,
  pkgs,
  config,
  namespace,
  ...
}:
{
  imports = lib.flatten [
    inputs.nixos-hardware.nixosModules.framework-amd-ai-300-series
    (lib.custom.scanPaths ./.) # Load all extra host-specific *.nix files
  ];

  ${namespace} = {
    roles.workstation.enable = true;
    opensnitch.enable = true;
    modules.hardware.radeon.enable = true;
    services.backup.enable = false;
    #    networking.granularFirewall.enable = true;
  };

  environment.systemPackages = lib.attrValues {
    inherit (pkgs)
      # gnupg - see yubikey.nix
      paperkey # printed gpg key backup utilitie
      pinentry-curses # for gpg-agent
      pinentry-gnome3 # for gpg-agent

      fw-ectool # FW16 fan speed, charge limit
      ;
  };

  # FIXME: need to add key
  services.remoteLuksUnlock.enable = false;

  systemd.user.services.xdg-desktop-portal = {
    overrideStrategy = "asDropin";
    unitConfig = {
      Wants = [ "xdg-desktop-portal-gnome.service" ];
      After = [ "xdg-desktop-portal-gnome.service" ];
    };
  };

  networking.hosts =
    let
      # inherit (config.hostSpec) domain;
    in
    {
      # Uncomment when on grove
      # ${subnets.grove.hosts.moth.ip} = [ "moth.${config.hostSpec.domain}" ];
      # Uncomment when on moat
      # ${subnets.moon.hosts.moon.ip} = [ "moon.${config.hostSpec.domain}" ];
    };

  nixpkgs.config.rocmSupport = config.hostSpec.useRocm;

}
