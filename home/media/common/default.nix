{ lib, ... }:
{
  imports = map (f: lib.custom.relativeToRoot "home/common/optional/${f}") [
    "ghostty.nix"
    "networking/protonvpn.nix"
  ];

}
