# Runs input-mirrors against local git repos with a fake reviewer (no network)
{ pkgs, lib, ... }:
{
  input-mirrors =
    pkgs.runCommand "input-mirrors-tests"
      {
        nativeBuildInputs = lib.attrValues { inherit (pkgs) git python3; };
      }
      ''
        cp ${../pkgs/input-mirrors}/*.py .
        python3 test_input_mirrors.py
        touch $out
      '';
}
