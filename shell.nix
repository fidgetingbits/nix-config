# Shell for bootstrapping flake-enabled nix and other tooling
{
  inputs,
  pkgs,
  checks,
  lib,
  ...
}:
let
  # New enough to get memory management improvements
  nix = pkgs.unstable.nixVersions.git;
  iets = inputs.iets.packages.${pkgs.stdenv.hostPlatform.system}.default;
in
{
  default = pkgs.mkShell {
    # Nix utility settings
    NIX_CONFIG = "extra-experimental-features = nix-command flakes pipe-operators";

    # iets defaults to 4 threads. Its docs measure no gain past 6
    IETS_WORKERS = "6";

    # Bootstrap script settings
    BOOTSTRAP_USER = "aa";
    BOOTSTRAP_SSH_PORT = "10022";
    BOOTSTRAP_SSH_KEY = "/home/aa/.ssh/id_yubikey";
    NIX_SECRETS_DIR = "/home/aa/dev/nix/config/nix-secrets";
    INTRODUS_DIR = "/home/aa/dev/nix/config/introdus";

    buildInputs = checks.pre-commit-check.enabledPackages;
    nativeBuildInputs =
      lib.attrValues {

        inherit (pkgs.unstable)
          # unstable new enough to have --list --group
          just
          # apply PRs to nixpkgs
          # https://discourse.nixos.org/t/patch-nixpkgs-using-cherry-picks-without-local-clone/76925
          ghcherry
          ;
        inherit (pkgs)
          home-manager
          git
          pre-commit
          sops
          statix
          git-crypt # encrypt secrets in git not suited for sops
          attic-client # for attic backup

          age # bootstrap script
          ssh-to-age # bootstrap script
          gum # shell script ricing
          host-gen-pass # Generate passwords/sops entries for new host
          gen-wireguard-keys # Generate wireguard/rosenpass keys
          ;
        inherit (pkgs.introdus)
          bootstrap-nixos # introdus script for bootstrapping new hosts
          check-sops
          pin-systemd-boot-entry
          json2nix
          ;
      }
      ++ [
        # introdus script for rebuilding a remote/local hosts
        # with optional per-host locking support
        # and evaluation by iets, which runs the real nix for what it can't do
        (
          (pkgs.introdus.rebuild-host.override {
            nix = inputs.iets.lib.mkClassic pkgs iets nix;
          }).overrideAttrs
            (_: {
              perHostLocks = true;
            })
        )
        nix
        iets
      ];

    shellHook =
      (checks.pre-commit-check.shellHook or "")
      # bash
      + ''
        if [ -z "''${SOPS_AGE_KEY_CMD:-}" ] && command -v sops-age-identity >/dev/null; then
            SOPS_AGE_KEY_CMD=$(command -v sops-age-identity)
            export SOPS_AGE_KEY_CMD
        fi
        # Shared just recipes, see just/base.just. Kept if already set, and left to
        # the checkout next to this repo if the locked introdus is too old
        if [ -z "''${INTRODUS_JUST:-}" ] && [ -d ${inputs.introdus}/just ]; then
            export INTRODUS_JUST=${inputs.introdus}/just
        fi

        # FIXME: This has a chicken and egg problem now because the lock file is encrypted, so we can't use it to
        # get git-crypt
          # If we don't already have a .git-crypt.key file and have a git-crypt
          # secret exposed via sops, then decode a copy and place it in the repo
          if [ ! -f .git-crypt.key ] && [ -f ~/.config/sops-nix/secrets/keys/git-crypt ]; then
              base64 -d ~/.config/sops-nix/secrets/keys/git-crypt > .git-crypt.key
              git-crypt unlock .git-crypt.key
          fi

          # Setup fly token if the secret exists
          if [ -f ~/.config/sops-nix/secrets/tokens/fly ]; then
              export FLY_ACCESS_TOKEN=$(cat ~/.config/fly.io/token)
          fi

          hostname_lock="locks/$(hostname).lock"
          if [ ! -f $hostname_lock ]; then
              nix flake update
              mv flake.lock $hostname_lock
              git add $hostname_lock
              echo "Created a new lock file at $hostname_lock"
          fi
      '';
  };
}
