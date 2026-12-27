# Accepts nix builds from other hosts as the unprivileged `builder` user.
#
# Each client signs what it builds locally (distributed-builds generates the
# signing key), and builders only accept inputs signed by a client's key. Until
# every client has a signing key, `builder` stays a trusted user.
# NOTE: Adding a new client key here requires rebuilding the build machines.
{
  config,
  lib,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.remote-builder;
  builderName = "builder";
  # The client's TPM builder key once fetched (just tpm-pubkeys), else its
  # older file key
  clientSshKey =
    host:
    let
      tpmKey = lib.custom.tpmPublicKey host "builder";
    in
    if tpmKey != null then tpmKey else cfg.legacyKeys.${host} or null;
  sshKeys = lib.filter (k: k != null) (map clientSshKey cfg.clients);
  signingKeys = lib.filter (k: k != null) (map lib.custom.nixSigningKey cfg.clients);
  allSign = lib.length signingKeys == lib.length cfg.clients;
in
{
  options.${namespace}.remote-builder = {
    enable = lib.mkEnableOption "accepting nix builds from other hosts";
    clients = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "ossa" ];
      description = "Hosts that offload builds here";
    };
    legacyKeys = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = {
        ossa = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFYjvsmKfKgABXqfbOSooKbRt6f3fHyfIJFLuIkFSmyz ossa";
      };
      description = "File-based builder keys, used for a client until its TPM key is fetched";
    };
  };

  config = lib.mkIf cfg.enable {
    users.users.${builderName} = {
      isSystemUser = true; # Forces < 1000 UID, which is ignored by sddm
      uid = 800; # Try to force it below 1000 since isSystemUser isn't working
      useDefaultShell = true;
      group = builderName;
      description = "Remote Nix Build User";
      openssh.authorizedKeys.keys = sshKeys;
    };

    users.groups.${builderName} = { };
    nix.settings =
      if allSign then
        {
          extra-trusted-public-keys = signingKeys;
          # allowed-users is limited to @users, which builder isn't in
          allowed-users = [ builderName ];
        }
      else
        { trusted-users = [ builderName ]; };
  };
}
