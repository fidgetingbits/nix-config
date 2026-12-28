# Text console readable from the sofa: 120 columns on the 4K TV.
#
# console.font can't do this, systemd-vconsole-setup fails on fonts over 32x32
{ lib, pkgs, ... }:
let
  setFont =
    tty:
    "-${lib.getExe' pkgs.kbd "setfont"} -C /dev/${tty} ${pkgs.spleen}/share/consolefonts/spleen-32x64.psfu";
in
{
  systemd.services = {
    "getty@".serviceConfig.ExecStartPre = setFont "%I";
    # SDDM takes tty1, so it has no getty. Fonts can only change in text mode,
    # which ends when SDDM starts.
    console-font = {
      description = "Large font on tty1";
      wantedBy = [ "multi-user.target" ];
      after = [
        "systemd-vconsole-setup.service"
        "plymouth-quit.service"
      ];
      before = [ "display-manager.service" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = setFont "tty1";
        RemainAfterExit = true;
      };
    };
  };
}
