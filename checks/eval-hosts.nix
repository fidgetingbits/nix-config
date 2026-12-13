# Eval-only checks for every host configuration.
#
# `nix flake check` on its own only confirms each nixosConfiguration's toplevel
# *is* a derivation, which doesn't force most module code. Forcing drvPath
# evaluates the whole system
# (every module, package and generated file) without building anything. The
# string context is dropped so the check never pulls in the system closure.
#
# NOTE: every host evaluates against the lock passed to `nix flake check`
# (`just check HOST` uses locks/HOST.lock). Use `just eval-all` to evaluate
# each host against its own lock.
{
  self,
  pkgs,
  lib,
}:
let
  mkCheck =
    name: system:
    lib.nameValuePair "eval-${name}" (
      pkgs.writeText "eval-${name}" (
        builtins.unsafeDiscardStringContext system.config.system.build.toplevel.drvPath
      )
    );
in
lib.mapAttrs' mkCheck self.nixosConfigurations
