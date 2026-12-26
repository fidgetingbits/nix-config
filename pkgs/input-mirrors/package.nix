{
  pkgs,
  lib,
  ...
}:
pkgs.writeShellApplication {
  name = "input-mirrors";
  runtimeInputs = lib.attrValues {
    inherit (pkgs)
      git
      openssh
      ;
    python = pkgs.python3.withPackages (p: [ p.anthropic ]);
  };

  text = ''
    exec python3 ${./input-mirrors.py} "$@"
  '';
}
