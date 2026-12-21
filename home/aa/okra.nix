{ lib, ... }:
{
  imports = map (f: lib.custom.relativeToRoot "home/common/optional/${f}") [
    "desktop"
    "ghostty.nix"
    "gnome-terminal.nix"
  ];

}
