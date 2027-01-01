{
  inputs,
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.services.remoteLuksUnlock;
  sealed = cfg.sealWithTpm && !config.hostSpec.isMinimal;
  initrdHostKey = "/etc/ssh/ssh_host_key";
in
{
  options = {
    services.remoteLuksUnlock = {
      enable = lib.mkEnableOption "Boot-time remote LUKS decrypt unlock service" // {
        default = config.hostSpec.useRemoteUnlock;
        defaultText = lib.literalExpression "config.hostSpec.useRemoteUnlock";
      };
      unlockOnly = lib.mkOption {
        type = lib.types.bool;
        default = true;
        example = false;
        description = "Only allow unlocking of the root filesystem as opposed to general SSH access";
      };
      sealWithTpm = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Seal the initrd host key and the notification settings with the TPM
          and PCR 7 (see initrd-tpm-credentials.nix) instead of appending them
          to the initrd in plain text. Needs lanzaboote.
        '';
      };
      ssh = lib.mkOption {
        type = lib.types.submodule {
          options = {
            port = lib.mkOption {
              type = lib.types.int;
              default = config.hostSpec.networking.ports.tcp.ssh;
              example = 22;
              description = "Port to listen for incoming SSH connections for remote LUKS unlock";
            };
            users = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ config.hostSpec.primaryUsername ];
              example = [
                "alice"
                "bob"
              ];
              #checks = ({ value, ... }: lib.all (n: config.users.users ? n) value);
              description = "List of users whose authorized keys will be allowed to LUKs unlock this host";
            };
            key = lib.mkOption {
              type = lib.types.nullOr (lib.types.either lib.types.path lib.types.str);
              default =
                if !cfg.enable then
                  null
                else if config.hostSpec.isMinimal then
                  lib.custom.relativeToRoot "hosts/${config.hostSpec.hostName}/initrd_ed25519_key"
                else
                  config.sops.secrets.${cfg.ssh.sopsKey}.path;
              defaultText = lib.literalExpression "the sops secret ssh.sopsKey, or hosts/<host>/initrd_ed25519_key on minimal installs";
              description = ''
                sshd host key for the initrd, as generated with `ssh-keygen -t ed25519 -f initrd_ed25519_key`.
                Defaults to the sops secret ssh.sopsKey; minimal installs use the key in the repo.
              '';
            };
            sopsKey = lib.mkOption {
              type = lib.types.str;
              default = "keys/ssh/initrd";
              description = "Entry in the host's sops file that holds the initrd host key";
            };
          };
        };
        default = { };
      };
      notify = lib.mkOption {
        type = lib.types.submodule {
          options = {
            enable = lib.mkOption {
              type = lib.types.bool;
              default = true;
              example = true;
              description = "Whether or not to configure email notification on boot to indicate SSH-based LUKs unlock is read";
            };
            to = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = config.hostSpec.email.olanAdmins;
              example = [ "admin@example.com" ];
              description = "List of emails to send unlock notifications to";
            };
            from = lib.mkOption {
              type = lib.types.str;
              default = config.hostSpec.email.luksUnlock;
              example = "notifications@example.com";
              description = "Email address to send unlock notifications from";
            };
            server = lib.mkOption {
              type = lib.types.str;
              default = config.hostSpec.email.externalServer;
              example = "smtp.protonmail.ch";
              description = "Notification SMTP server";
            };
            port = lib.mkOption {
              type = lib.types.int;
              default = lib.toInt config.hostSpec.email.externalPort;
              example = 587;
              description = "Port of notification SMTP Server";
            };
            user = lib.mkOption {
              type = lib.types.str;
              default = config.hostSpec.email.luksUnlock;
              example = "notifications@example.com";
              description = "SMTP username for authentication";
            };
            passwordSopsKey = lib.mkOption {
              type = lib.types.str;
              default = "passwords/luks-notify";
              description = "Entry in shared.yaml that holds the SMTP password";
            };
          };
        };
        default = { };
      };
    };
  };

  config = lib.mkIf config.services.remoteLuksUnlock.enable {
    boot.initrd =
      let
        recipients = lib.concatStringsSep ", " cfg.notify.to;
        host = config.networking.hostName;
        luksReadyScript = pkgs.writeShellScript "luks-ready-notify" ''
          ${pkgs.msmtp}/bin/msmtp -C /etc/msmtprc --logfile /dev/null -t <<EOF
          Subject: [${host}: boot] LUKS Unlock Ready
          To: ${recipients}

          ${host} is booted and ssh for LUKS unlock is ready
          EOF
        '';
      in
      {
        luks.forceLuksSupportInInitrd = true;
        # Runtime files from sops, appended to the initrd at bootloader install
        secrets = lib.optionalAttrs (cfg.notify.enable && !config.hostSpec.isMinimal && !sealed) {
          "/etc/msmtprc" = config.sops.templates."initrd-msmtprc".path;
        };
        network = {
          enable = true;
          ssh = {
            enable = true;
            port = cfg.ssh.port;
            authorizedKeys =
              cfg.ssh.users
              |> map (user: config.users.users.${user}.openssh.authorizedKeys.keys)
              |> lib.concatLists;
            hostKeys = lib.optional (!sealed) cfg.ssh.key;
            ignoreEmptyHostKeys = sealed;
            extraConfig = ''
              PrintMotd yes
            ''
            + lib.optionalString sealed ''
              HostKey ${initrdHostKey}
            '';
          };
        };

        systemd = {
          emergencyAccess = cfg.unlockOnly;
          contents = {
            "/etc/motd".text = ''
              Use systemd-tty-ask-password-agent
            '';
          }
          // lib.optionalAttrs cfg.notify.enable {
            # msmtp verifies the SMTP server's certificate against this bundle
            "/etc/ssl/certs/ca-certificates.crt".source = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
          };
          users.root.shell = if cfg.unlockOnly then "/bin/systemd-tty-ask-password-agent" else "/bin/bash";

          extraBin =
            lib.optionalAttrs (!cfg.unlockOnly) {
              ip = lib.getExe' pkgs.iproute2 "ip";
              ping = lib.getExe' pkgs.iputils "ping";
            }
            // lib.optionalAttrs cfg.notify.enable {
              msmtp = lib.getExe' pkgs.msmtp "msmtp";
              luks-ready-notify = luksReadyScript;
            };

          # Configure system to auto-reboot instead of hang on emergency
          # this allows retrying if passphrase was pasted incorrectly
          targets.emergency.wants = [
            "initrd-reboot.timer"
          ];

          timers = {
            initrd-reboot = {
              unitConfig.DefaultDependencies = false;
              timerConfig = {
                OnActiveSec = "10";
                Unit = "initrd-reboot.service";
              };
              conflicts = [ "shutdown.target" ];
              before = [
                "timers.target"
                "shutdown.target"
              ];
            };
          };

          services = {
            initrd-reboot = {
              description = "Reboot device to avoid hang on emergency access";
              unitConfig.DefaultDependencies = false;
              serviceConfig = {
                Type = "oneshot";
                ExecStart = "systemctl reboot";
              };
            };
          }
          // lib.optionalAttrs cfg.notify.enable {
            luks-ready-notify = {
              description = "Email notification when LUKS unlock via SSH is ready";
              unitConfig.DefaultDependencies = false;
              after = [
                "network-online.target"
                "initrd-nixos-copy-secrets.service"
              ];
              before = [
                "sshd.service"
              ];
              wants = [
                "network-online.target"
                "initrd-nixos-copy-secrets.service"
              ];
              wantedBy = [ "sshd.service" ];

              serviceConfig = {
                Type = "oneshot";
                ExecStart = "${luksReadyScript}";
                StandardOutput = "journal";
                StandardError = "journal";
              };
            };
          };
        };
      };
    ${namespace}.initrdTpmCredentials = lib.mkIf sealed {
      files = {
        initrd-ssh-host-key = {
          source = cfg.ssh.key;
          target = initrdHostKey;
        };
      }
      // lib.optionalAttrs cfg.notify.enable {
        initrd-msmtprc = {
          source = config.sops.templates."initrd-msmtprc".path;
          target = "/etc/msmtprc";
        };
      };
      neededBy = [ "sshd.service" ] ++ lib.optional cfg.notify.enable "luks-ready-notify.service";
    };

    sops = lib.mkIf (!config.hostSpec.isMinimal) {
      secrets = {
        ${cfg.ssh.sopsKey} = { };
      }
      // lib.optionalAttrs cfg.notify.enable {
        ${cfg.notify.passwordSopsKey}.sopsFile = "${lib.toString inputs.nix-secrets}/sops/shared.yaml";
      };
      templates."initrd-msmtprc" = lib.mkIf cfg.notify.enable {
        content = ''
          defaults
          syslog on

          account default
          auth on
          from ${cfg.notify.from}
          host ${cfg.notify.server}
          password ${config.sops.placeholder.${cfg.notify.passwordSopsKey}}
          port ${toString cfg.notify.port}
          syslog LOG_MAIL
          tls on
          tls_starttls on
          tls_trust_file /etc/ssl/certs/ca-certificates.crt
          user ${cfg.notify.user}
        '';
      };
    };

    assertions = [
      {
        # Check the path value itself: interpolating it into a string would copy it
        # to the store first, which fails with "path does not exist" before this
        # assertion's message can be shown.
        # A string key (the sops default) only exists at runtime, so only check path values.
        assertion =
          cfg.ssh.key != null && (!builtins.isPath cfg.ssh.key || builtins.pathExists cfg.ssh.key);
        message = ''
          You must generate an ssh key:
            ssh-keygen -t ed25519 -f ${config.services.remoteLuksUnlock.ssh.key}
        '';
      }
    ];
  };
}
