{ lib, secrets, ... }:
let
  # use path relative to the root of this project
  relativeToRoot = lib.path.append ../.;
in
{
  inherit relativeToRoot;

  # Public half of a TPM-held SSH key, as fetched with `just tpm-pubkeys <host>`
  # into nix-secrets keys/<host>/tpm/<name>.pub. null if none.
  tpmPublicKey =
    host: name:
    let
      file = "${lib.toString secrets}/keys/${host}/tpm/${name}.pub";
    in
    if lib.pathExists file then lib.trim (lib.readFile file) else null;

  # Public half of the SSH key a host's user logs in to microVMs with, from
  # nix-secrets keys/<host>/microvms.pub (`just microvm-keys <host>`).
  microvmLoginKey =
    host:
    let
      file = "${lib.toString secrets}/keys/${host}/microvms.pub";
    in
    lib.throwIfNot (lib.pathExists file)
      "nix-secrets has no keys/${host}/microvms.pub, run: just microvm-keys ${host}"
      (lib.trim (lib.readFile file));

  # programs.ssh.knownHosts entries for a host's microVMs, from nix-secrets
  # keys/<host>/microvms/<vm>.pub (`just microvm-keys <host>`). VMs without one
  # are left out, so ssh asks about their key as usual.
  microvmKnownHosts =
    host: vms:
    let
      file = name: "${lib.toString secrets}/keys/${host}/microvms/${name}.pub";
    in
    vms
    |> lib.filterAttrs (name: _: lib.pathExists (file name))
    |> lib.mapAttrs (
      name: vm: {
        hostNames = [
          name
          vm.specialArgs.vmSpecs.ip
        ];
        publicKey = lib.trim (lib.readFile (file name));
      }
    );

  # Public nix signing key of a host that offloads builds, from nix-secrets
  # keys/<host>/nix-signing.pub (`just nix-signing-key <host>`). null if none.
  nixSigningKey =
    host:
    let
      file = "${lib.toString secrets}/keys/${host}/nix-signing.pub";
    in
    if lib.pathExists file then lib.trim (lib.readFile file) else null;
}
