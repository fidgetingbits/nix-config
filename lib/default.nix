{ lib, secrets, ... }:
let
  # use path relative to the root of this project
  relativeToRoot = lib.path.append ../.;
in
{
  inherit relativeToRoot;

  # Public half of a TPM-held SSH key, as fetched with `just tpm-pubkeys <host>`
  # into nix-secrets keys/<host>/tpm/<name>.pub. null until it has been fetched,
  # so callers can fall back to the old key during the switch-over.
  tpmPublicKey =
    host: name:
    let
      file = "${lib.toString secrets}/keys/${host}/tpm/${name}.pub";
    in
    if lib.pathExists file then lib.trim (lib.readFile file) else null;

  # Public nix signing key of a host that offloads builds, from nix-secrets
  # keys/<host>/nix-signing.pub (`just nix-signing-key <host>`). null if none.
  nixSigningKey =
    host:
    let
      file = "${lib.toString secrets}/keys/${host}/nix-signing.pub";
    in
    if lib.pathExists file then lib.trim (lib.readFile file) else null;
}
