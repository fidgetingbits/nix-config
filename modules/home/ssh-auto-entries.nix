{
  inputs,
  outputs,
  config,
  osConfig,
  lib,
  namespace,
  pkgs,
  secrets,
  ...
}:
let
  cfg = config.sshAutoEntries;
  vpn = osConfig.${namespace}.wireguard;
  gitServers = [
    "github.com"
    "gitlab.com"
    "codeberg.org"
    "git.sr.ht"
  ];
in
{
  options = {
    sshAutoEntries = {
      enable = lib.mkEnableOption "Auto Configure SSH Host Entries";
      vanillaHosts = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "";
      };
      unlockableHosts = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "";
      };
      vpnHosts = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "foo" ];
        description = "Hosts from this config that roaming VPN clients should reach over the VPN when it works, and at their public address otherwise";
      };
      identityFiles = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ (if cfg.useYubikey then "id_yubikey" else "id_ed25519") ];
        description = "Identity file name to use as default for hosts";
      };
      defaultUser = lib.mkOption {
        type = lib.types.str;
        default = "aa";
        description = "Default ssh user if the host being built doesn't have a hostSpec primaryUsername";
        example = "wukong";
      };
      domain = lib.mkOption {
        type = lib.types.str;
        default = osConfig.hostSpec.domain;
        description = "Common domain of hosts in this config and those administrated by the owner";
        example = "example.com";
      };
      extraGitServers = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "git.example.com" ];
        description = ''
          A list of extra git servers to associate identities with.
          These will be added to the standard set: ${lib.concatStringsSep ", " gitServers}'';
      };
      useYubikey = lib.mkOption {
        type = lib.types.bool;
        default = osConfig.hostSpec.useYubikey;
        description = "Whether the host has yubikeys available";
      };
      ykDomainHosts = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Host names that accept yubikey auth, that have a common domain suffix, and that aren't part of this nixos config";
      };
      ykNoDomainHosts = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Host names that accept yubikey auth, that have no common domain suffix, and that aren't part of this nixos config";
      };
      secretSettings = lib.mkOption {
        type = lib.types.anything;
        default =
          (secrets.networking.ssh.settings lib)
          // lib.optionalAttrs osConfig.hostSpec.isWork (secrets.work.ssh.settings lib);
        description = "Settings from nix-secrets repo that won't be shown in plaintext in the repo.";
      };
    };
  };

  config =
    let
      # Reading another host's config here would evaluate all of its modules
      inherit (outputs.lib) hostSpecs;
      isCoreHost = n: ((n != "iso") && !(lib.hasSuffix "Minimal" n));
      nixosHostNames =
        outputs.nixosConfigurations
        |> lib.attrNames
        # nixfmt hack
        |> lib.filter isCoreHost;

      nixosHostsUnlockable =
        (
          hostSpecs
          |> lib.filterAttrs (name: spec: (isCoreHost name) && spec.useRemoteUnlock)
          |> lib.attrNames
        )
        ++ cfg.unlockableHosts;
      nixosHostsUnlockableNames = lib.lists.map (host: "${host}-unlock") nixosHostsUnlockable;

      # There are a subset of hosts where yubikey is used for authentication.
      # A yubikey-supported ssh config entry is constructed for each host some with
      # domains and some without.
      ykDomainHosts =
        cfg.ykDomainHosts # Configured entries
        ++ nixosHostNames # Auto-generated entries
        ++ secrets.networking.ssh.ykDomainHosts; # Secret entries
      ykNoDomainHosts =
        cfg.ykNoDomainHosts # Configured entries
        ++ nixosHostsUnlockableNames # Auto-generated unlock entries
        ++ secrets.networking.ssh.ykNoDomainHosts; # Secret entries

      # Add domain to each host name
      genDomains = lib.map (h: "${h}.${cfg.domain}");
      withDomains = hosts: hosts ++ (genDomains hosts);
      ykHosts =
        (withDomains ykDomainHosts) ++ ykNoDomainHosts
        #
        |> lib.concatStringsSep " ";

      # Only a subset of hosts are trusted enough to allow agent forwarding
      forwardAgentHosts =
        secrets.networking.ssh.forwardAgentUntrusted
        |> lib.foldl' (acc: b: lib.filter (a: a != b) acc) ykDomainHosts;

      forwardAgentHostsString =
        withDomains forwardAgentHosts
        #
        |> lib.concatStringsSep " ";

      # Super keys are yubikeys that have access to every host
      yubikeyPath = "hosts/common/users/super/keys";

      # There is a list of yubikey pubkeys in keys/yubikey. Build a list of
      # corresponding private key files in .ssh
      yubikeys =
        lib.lists.forEach
          (
            "${yubikeyPath}/"
            |> lib.custom.relativeToRoot
            |> lib.readDir
            # nixfmt hack
            |> lib.attrNames
          )
          # id_drzt.pub -> id_drzt
          (key: lib.substring 0 (lib.stringLength key - lib.stringLength ".pub") key);

      vanillaHosts = cfg.vanillaHosts ++ nixosHostNames;

      vanillaHostsConfig =
        vanillaHosts
        |> lib.lists.map (host: {
          "${host}" = lib.hm.dag.entryAfter [ "yubikey-hosts" ] {
            Match = "host ${host},${host}.${osConfig.hostSpec.domain}";
            HostName = "${host}.${osConfig.hostSpec.domain}";
            Port = osConfig.hostSpec.networking.ports.tcp.ssh;
            User = hostSpecs.${host}.primaryUsername or cfg.defaultUser;
          };
        })
        |> lib.attrsets.mergeAttrsList;

      # On a VPN client, `ssh <host>` goes over the tunnel if the host answers
      # there, and to its public address otherwise.
      # <host>.<domain> and <host>-unlock always use the public address.
      vpnHostsConfig =
        lib.optionals (osConfig.hostSpec.isRoaming && vpn.dns.enable) cfg.vpnHosts
        |> lib.lists.map (
          host:
          let
            vpnName = "${host}.${osConfig.${namespace}.services.wireguard-dns.zone}";
            publicName = "${host}.${osConfig.hostSpec.domain}";
            port = osConfig.hostSpec.networking.ports.tcp.ssh;
            probe = "${lib.getExe' pkgs.coreutils "timeout"} 2 ${lib.getExe pkgs.netcat} -z ${vpnName} ${toString port} >/dev/null 2>&1";
          in
          {
            # Has to come first, because ssh uses the first HostName it finds
            "${host}-vpn" = lib.hm.dag.entryBefore [ host ] {
              header = ''Match originalhost ${host} exec "${probe}"'';
              HostName = vpnName;
              # Same known_hosts entry as the public address
              HostKeyAlias = if port == 22 then publicName else "[${publicName}]:${toString port}";
              Port = port;
              User = hostSpecs.${host}.primaryUsername or cfg.defaultUser;
            };
          }
        )
        |> lib.attrsets.mergeAttrsList;

      # Public initrd host keys, read from nix-secrets keys/<host>/initrd*.pub. A
      # host can have more than one (e.g. the minimal-install key and the
      # full-install key).
      initrdHostKeys =
        host:
        let
          dir = "${lib.toString inputs.nix-secrets}/keys/${host}";
        in
        if lib.pathExists dir then
          lib.readDir dir
          |> lib.attrNames
          |> lib.filter (f: lib.hasPrefix "initrd" f && lib.hasSuffix ".pub" f)
          |> map (
            f:
            let
              key = lib.trim (lib.readFile (dir + "/${f}"));
            in
            lib.throwIf (key == "") "nix-secrets keys/${host}/${f} is empty" key
          )
        else
          [ ];
      knownUnlockHostsFile = ".ssh/known_hosts_unlock";

      # Generate an remote unlock entry for every host we have that uses ssh in initrd
      unlockableHostsConfig =
        nixosHostsUnlockable
        |> lib.lists.map (host: {
          "${host}-unlock" = lib.hm.dag.entryAfter [ "yubikey-hosts" ] (
            {
              HostName = "${host}.${osConfig.hostSpec.domain}";
              User = "root";
              Port = osConfig.hostSpec.networking.ports.tcp.ssh;
            }
            // (
              if initrdHostKeys host != [ ] then
                {
                  # The initrd answers on the same name and port as the running
                  # system with a different host key, so check it under its own
                  # name against the pinned keys only.
                  HostKeyAlias = "${host}-unlock";
                  UserKnownHostsFile = "${config.home.homeDirectory}/${knownUnlockHostsFile}";
                  StrictHostKeyChecking = "yes";
                }
              else
                {
                  UserKnownHostsFile = "/dev/null";
                  StrictHostKeyChecking = "no";
                }
            )
          );
        })
        |> lib.attrsets.mergeAttrsList;

      identityFiles = lib.lists.forEach cfg.identityFiles (
        file: "${config.home.homeDirectory}/.ssh/${file}"
      );
    in

    lib.mkIf cfg.enable {
      programs.ssh = {
        settings = {
          #   # Only forward agent to hosts that need it
          "${forwardAgentHostsString}" = lib.hm.dag.entryAfter [ "yubikey-hosts" ] {
            ForwardAgent = true;
          };
          "${lib.concatStringsSep " " (gitServers ++ cfg.extraGitServers)}" = {
            User = "git";
            # NOTE: not included above because we may need to supply a token
            # when using iso, etc. Also don't want to forward the agent to git
            # servers.
            IdentityFile = identityFiles;
          };
          "*" = lib.hm.dag.entryAfter [ "yubikey-hosts" ] {
            # FIXME(ssh): Control path stuff should probably be for a limited set of systems only?
            ControlMaster = "auto";
            ControlPath = "${config.home.homeDirectory}/.ssh/sockets/S.%r@%h:%p";
            ControlPersist = "60m";
            # Avoids infinite hang if control socket connection interrupted. ex:
            # vpn goes down/up
            ServerAliveCountMax = 3;
            ServerAliveInterval = 5; # 3 * 5s
            HashKnownHosts = true;
            AddKeysToAgent = "yes";
            SetEnv = {
              TERM = "xterm-256color";
            };
          };
        }
        // lib.optionalAttrs cfg.useYubikey {
          "${ykHosts}" = lib.hm.dag.entryAfter [ "*" ] {
            IdentitiesOnly = true;
            IdentityFile = identityFiles;
          };
        }
        // cfg.secretSettings
        // vanillaHostsConfig
        // vpnHostsConfig
        // unlockableHostsConfig;
        # };
      };

      # NOTE: Yubikey .pub files aren't stored in .ssh/ root otherwise they're
      # picked up by ssh-agent, and will used before manual password login or other
      # keys, which can exhaust the maximum number of authentication attempts
      home.file =
        yubikeys
        |> lib.lists.map (key: {
          ".ssh/yubikeys/${key}.pub".source = lib.custom.relativeToRoot "${yubikeyPath}/${key}.pub";
        })
        |> lib.attrsets.mergeAttrsList
        |> lib.optionalAttrs cfg.useYubikey
        |> lib.mergeAttrs {
          # Pinned initrd host keys, see unlockableHostsConfig
          ${knownUnlockHostsFile}.text =
            nixosHostsUnlockable
            |> lib.concatMap (host: map (key: "${host}-unlock ${key}") (initrdHostKeys host))
            |> lib.concatLines;
        };

    };
}
