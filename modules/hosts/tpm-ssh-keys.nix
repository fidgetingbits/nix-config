# SSH keys held by the host's TPM, served by one ssh-tpm-agent per purpose.
#
# Each entry in `keys` gets:
#   - a oneshot (tpm-ssh-keygen-<name>) that creates the key inside the TPM the
#     first time it runs, in <keyDir>/<name>/key.tpm, with key.pub next to it
#   - an agent (ssh-tpm-agent-<name>) running as the key's user, listening on
#     /run/ssh-tpm-agent-<name>/agent.sock, that only holds that one key
#
# Clients use the key with:
#   ssh -o IdentityAgent=<socket> -o IdentitiesOnly=yes -i <publicKey> ...
#
# The .tpm blob can only be used by this host's TPM, so it's safe to back up,
# but it can't be restored onto another machine. Clearing the TPM (some
# firmware updates do this) makes it unusable; the keygen unit then creates a
# new key on the next boot.
#
# Bring-up and re-keying: see docs/tpm-ssh-keys.md.
{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  cfg = config.${namespace}.tpmSshKeys;
  inherit (lib) types;
  pkg = pkgs.ssh-tpm-agent;
  hostName = config.networking.hostName;

  keyModule =
    { name, config, ... }:
    {
      options = {
        user = lib.mkOption {
          type = types.str;
          default = "root";
          description = "User the agent runs as and that may use the key";
        };
        group = lib.mkOption {
          type = types.str;
          default = "root";
          description = "Group of the agent socket";
        };
        bits = lib.mkOption {
          type = types.enum [
            2048
            3072
          ];
          default = 3072;
          description = ''
            RSA key size. TPMs without RSA-3072 support fall back to 2048 at
            key creation (logged by the keygen unit).
          '';
        };
        dir = lib.mkOption {
          type = types.str;
          readOnly = true;
          default = "${cfg.keyDir}/${name}";
          description = "Directory holding key.tpm and key.pub";
        };
        publicKey = lib.mkOption {
          type = types.str;
          readOnly = true;
          default = "${config.dir}/key.pub";
          description = "Public key file, for ssh -i";
        };
        socket = lib.mkOption {
          type = types.str;
          readOnly = true;
          default = "/run/ssh-tpm-agent-${name}/agent.sock";
          description = "Agent socket, for ssh -o IdentityAgent=";
        };
      };
    };

  keygenScript =
    name: key:
    pkgs.writeShellApplication {
      name = "tpm-ssh-keygen-${name}";
      runtimeInputs = [
        pkg
        pkgs.coreutils
        pkgs.util-linux
      ];
      text = ''
        dir=${lib.escapeShellArg key.dir}
        # Left by ssh-tpm-keygen when $HOME was the key dir. The agent reads the
        # whole dir, and fails on one that its user can't open
        rm -rf "$dir/.ssh"
        if [ -e "$dir/key.tpm" ]; then
          exit 0
        fi
        install -d -m 0700 -o ${key.user} -g ${key.group} "$dir"
        comment=${lib.escapeShellArg "${name}@${hostName}"}
        if ! ssh-tpm-keygen -t rsa -b ${toString key.bits} -N "" -C "$comment" -f "$dir/key"; then
          logger -t tpm-ssh-keys "RSA-${toString key.bits} failed for ${name}, trying RSA-2048"
          rm -f "$dir/key.tpm" "$dir/key.pub"
          ssh-tpm-keygen -t rsa -b 2048 -N "" -C "$comment" -f "$dir/key"
        fi
        chown ${key.user}:${key.group} "$dir/key.tpm" "$dir/key.pub"
        chmod 0600 "$dir/key.tpm"
        chmod 0644 "$dir/key.pub"
        logger -t tpm-ssh-keys "created ${name} key: $(cat "$dir/key.pub")"
      '';
    };
in
{
  options.${namespace}.tpmSshKeys = {
    enable = lib.mkEnableOption "TPM-held SSH keys served by ssh-tpm-agent" // {
      default = config.${namespace}.services.backup.enable;
      defaultText = lib.literalExpression "config.${namespace}.services.backup.enable";
    };
    keyDir = lib.mkOption {
      type = types.str;
      default = "${config.hostSpec.persistFolder}/etc/ssh/tpm";
      description = "Where the TPM key blobs live. Must survive reboots.";
    };
    keys = lib.mkOption {
      type = types.attrsOf (types.submodule keyModule);
      default = { };
      example = {
        backup = { };
        tunnel.user = "autossh";
      };
      description = "Keys to create and serve, by purpose";
    };
  };

  config = lib.mkIf cfg.enable {
    security.tpm2.enable = true;
    environment.systemPackages = [ pkg ];

    users.users = lib.mapAttrs' (_: key: lib.nameValuePair key.user { extraGroups = [ "tss" ]; }) (
      lib.filterAttrs (_: key: key.user != "root") cfg.keys
    );

    systemd.services = lib.mkMerge (
      lib.mapAttrsToList (name: key: {
        "tpm-ssh-keygen-${name}" = {
          description = "Create the ${name} SSH key in the TPM if missing";
          wantedBy = [ "multi-user.target" ];
          after = [ "local-fs.target" ];
          unitConfig.ConditionPathExists = "/dev/tpmrm0";
          # ssh-tpm-keygen panics without $HOME, even with -f, and creates .ssh in it
          environment.HOME = "/run/tpm-ssh-keygen-${name}";
          serviceConfig = {
            RuntimeDirectory = "tpm-ssh-keygen-${name}";
            RuntimeDirectoryMode = "0700";
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = lib.getExe (keygenScript name key);
          };
        };
        "ssh-tpm-agent-${name}" = {
          description = "ssh-tpm-agent for the ${name} key";
          wantedBy = [ "multi-user.target" ];
          requires = [ "tpm-ssh-keygen-${name}.service" ];
          after = [ "tpm-ssh-keygen-${name}.service" ];
          unitConfig.ConditionPathExists = "/dev/tpmrm0";
          environment.HOME = key.dir;
          serviceConfig = {
            ExecStart = "${pkg}/bin/ssh-tpm-agent -l ${key.socket} --key-dir ${key.dir}";
            User = key.user;
            Group = key.group;
            SupplementaryGroups = [ "tss" ];
            RuntimeDirectory = "ssh-tpm-agent-${name}";
            RuntimeDirectoryMode = "0700";
            Restart = "on-failure";
            # The agent only needs the TPM, its key dir and its socket
            NoNewPrivileges = true;
            ProtectSystem = "strict";
            ProtectHome = true;
            ReadOnlyPaths = [ key.dir ];
            PrivateTmp = true;
            PrivateNetwork = true;
            DevicePolicy = "closed";
            DeviceAllow = [ "/dev/tpmrm0 rw" ];
            RestrictAddressFamilies = [ "AF_UNIX" ];
            ProtectKernelTunables = true;
            ProtectKernelModules = true;
            ProtectControlGroups = true;
            LockPersonality = true;
            MemoryDenyWriteExecute = true;
            SystemCallArchitectures = "native";
          };
        };
      }) cfg.keys
    );
  };
}
