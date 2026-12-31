# Run programs' own checkers on the config files we generate for them, so a
# typo fails the build instead of being skipped at runtime. Only programs whose
# module doesn't already do this need an entry.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (config) environment services;

  check =
    name: package: script:
    pkgs.runCommandLocal "check-${name}-config" { nativeBuildInputs = [ package ]; } ''
      ${script}
      touch $out
    '';
in
{
  system.checks =
    lib.optionals services.keyd.enable (
      lib.mapAttrsToList (
        name: _:
        check "keyd-${name}" pkgs.keyd ''
          keyd check ${environment.etc."keyd/${name}.conf".source}
        ''
      ) services.keyd.keyboards
    )
    ++ lib.optional services.monit.enable (
      # The include and log only exist at runtime, and monit wants a private file
      check "monit" pkgs.monit ''
        sed "\|^include /run/|d; s|^set log .*|set log $PWD/monit.log|" \
          ${environment.etc.monitrc.source} > monitrc
        chmod 700 monitrc
        HOME=$PWD monit -t -c "$PWD/monitrc"
      ''
    )
    ++ lib.optional services.dnsmasq.enable (
      check "dnsmasq" pkgs.dnsmasq ''
        dnsmasq --test -C ${services.dnsmasq.configFile}
      ''
    )
    ++ lib.optional config.programs.msmtp.enable (
      # The password only exists at runtime
      check "msmtp" pkgs.msmtp ''
        sed 's|^passwordeval .*|password x|' ${environment.etc.msmtprc.source} > msmtprc
        chmod 600 msmtprc
        msmtp -C msmtprc --pretend nobody@localhost < /dev/null
      ''
    );
}
