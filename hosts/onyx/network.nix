{
  config,
  namespace,
  ...
}:
let
  olan = config.hostSpec.networking.subnets.o-lan;
in
{
  networking.networkmanager.enable = true;

  ${namespace} = {
    networking.granularFirewall.enable = true;

    # Remote hosts aren't automatically VPN clients like local roaming ones are.
    # Only route the VPN itself and the backup server, not the whole home LAN.
    wireguard = {
      enable = true;
      role = "client";
      allowedIPs = [
        olan.wg-subnet.cidr
        "${olan.hosts.oath.ip}/32"
      ];
      dns.enable = true;
    };
  };
}
