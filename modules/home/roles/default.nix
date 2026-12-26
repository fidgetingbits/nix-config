# Roles only turn flags on, always with mkDefault, so a host can opt out with a plain value.
{ lib, ... }:
{
  imports = lib.custom.scanPaths ./.;
}
