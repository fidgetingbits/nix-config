{ lib, ... }:
{
  hostSpec = {
    hostName = "ooze";
    primaryUsername = lib.mkForce "aa";
    isProduction = lib.mkForce true;
    isServer = lib.mkForce true;
    isImpermanent = lib.mkForce true;
    useRemoteUnlock = true;
    useWindowManager = lib.mkForce false;
  };
}
