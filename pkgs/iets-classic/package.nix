# Nix with iets under its command names, for use as nix.package. iets runs the
# real Nix for anything it doesn't implement.
#
# Same as https://github.com/numtide/iets/blob/v0.5.0/nix/classic.nix, which the
# nixpkgs iets package doesn't include.
{
  pkgs,
  lib,
  runCommand,
  lndir,
  nix,
  iets ? pkgs.unstable.iets,
  ...
}:
let
  outputs = map (o: nix.${o}) (
    lib.intersectLists [
      "out"
      "man"
      "doc"
    ] nix.outputs
  );
in
runCommand "iets-classic-${nix.version}"
  {
    # NixOS reads pname and version of nix.package
    passthru = { inherit (nix) pname version; };
    meta.mainProgram = "nix";
  }
  ''
    mkdir -p $out/bin $out/share/iets
    for o in ${lib.concatStringsSep " " outputs}; do
      ${lib.getExe lndir} -silent $o $out
    done
    # Nix's own links are relative to `nix`, which would end up at iets here
    for f in ${nix}/bin/*; do
      ln -sf $f $out/bin/
    done
    # Tells iets where the real Nix is, because the links below shadow it
    echo -n "${nix}/bin" > $out/share/iets/real-nix-bin
    for n in nix-instantiate nix-build nix-eval-jobs nix-shell nix; do
      ln -sf ${lib.getExe iets} $out/bin/$n
    done
  ''
