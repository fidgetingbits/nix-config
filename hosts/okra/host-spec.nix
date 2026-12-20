{ lib, ... }:
{
  hostSpec = {
    hostName = "okra";
    primaryUsername = "aa";

    isProduction = lib.mkForce false;
    persistFolder = lib.mkForce "/persist";
    isImpermanent = lib.mkForce true;
    defaultDesktop = "gnome";
  };
}
