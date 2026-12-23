{ lib, namespace, ... }:
{
  imports = map (f: lib.custom.relativeToRoot "home/common/optional/${f}") [
    "desktop"
  ];

  ${namespace} = {
    ghostty.enable = true;
    gnome-terminal.enable = true;
  };
}
