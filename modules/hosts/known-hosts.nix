# System-wide known hosts for our own and work machines. introdus adds the
# public forges to the same list.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (config.hostSpec) isWork networking work;
in
{
  programs.ssh.knownHostsFiles = lib.mkAfter (
    [ (pkgs.writeText "custom_private_known_hosts" networking.ssh.knownHostsFileContents) ]
    ++ lib.optional isWork (
      pkgs.writeText "custom_work_known_hosts" (work.ssh.knownHostsFileContents or "")
    )
  );
}
