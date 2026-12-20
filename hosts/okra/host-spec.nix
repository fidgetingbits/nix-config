{ lib, ... }:
{
  hostSpec = {
    hostName = "okra";
    primaryUsername = "aa";

    isProduction = lib.mkForce false;
    isImpermanent = lib.mkForce true;
    defaultDesktop = "gnome";
  };
}
