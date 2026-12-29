# Boot entries, Secure Boot and hardware facts

# Pin the current nixos generation of a host to the systemd-boot loader menu
[group("admin")]
pin HOST=`hostname`:
    pin-systemd-boot-entry {{ HOST }}

# Generate remote facter.json and add it to the repo. Mostly for migrating hosts. Use nixos-bootstrap otherwise
[group("admin")]
facter HOST="":
    #!/usr/bin/env bash
    set -euo pipefail
    source {{ HELPERS_PATH }}
    source {{ nix_config_dir }}/scripts/host-run.sh
    target_host "{{ HOST }}"
    host_run "sudo nix run --option experimental-features 'nix-command flakes' nixpkgs#nixos-facter -- -o /tmp/facter.json && sudo chmod 644 /tmp/facter.json"
    mkdir -p "hosts/$host"
    host_cp /tmp/facter.json "hosts/$host/facter.json"
    if ! grep facter .gitattributes | grep -q crypt; then
        echo "WARNING: You are potentially exposing your facter.json file publicly. Add a git-crypt entry to .gitattributes"
        exit 0
    fi
    echo "Added and generated hosts/$host/facter.json"
    git add "hosts/$host/facter.json"

# NOTE: Run before enabling secureBoot on HOST. Keeps existing keys and only
# refreshes the backup in sops/HOST.yaml (keys/secureboot). See docs/secure-boot.md

# Create HOST's Secure Boot keys and back them up to sops
[group("admin")]
secure-boot-keys HOST="":
    #!/usr/bin/env bash
    set -euo pipefail
    source {{ HELPERS_PATH }}
    source {{ nix_config_dir }}/scripts/host-run.sh
    target_host "{{ HOST }}"
    secrets=${NIX_SECRETS_DIR:-../nix-secrets}
    if [ -z "${SOPS_AGE_KEY_CMD:-}" ] && command -v sops-age-identity >/dev/null; then
        SOPS_AGE_KEY_CMD=$(command -v sops-age-identity)
        export SOPS_AGE_KEY_CMD
    fi
    if host_run sudo test -d /var/lib/sbctl/keys; then
        green "$host already has Secure Boot keys, keeping them"
    elif yes_or_no "Create Secure Boot keys on $host?"; then
        host_run 'sudo nix shell nixpkgs#sbctl -c sbctl create-keys'
    else
        exit 1
    fi
    # On impermanent hosts /var/lib/sbctl only persists once secureBoot is
    # enabled, so also put the keys where that bind mount will come from
    host_run 'if [ -d /persist ] && ! mountpoint -q /var/lib/sbctl; then
        sudo install -d -m 0700 /persist/var/lib/sbctl &&
        sudo cp -a /var/lib/sbctl/. /persist/var/lib/sbctl/
    fi'
    owner_keys_here=0
    host_run sudo test -e /var/lib/sbctl/keys/PK/PK.key && owner_keys_here=1
    if [ "$owner_keys_here" = 0 ]; then
        yellow "$host has no PK/KEK private keys, so the sops backup (which has them) is left as it is"
    elif yes_or_no "Back up $host's Secure Boot keys to sops/$host.yaml?"; then
        host_run 'sudo tar -C /var/lib/sbctl -czf - . | base64 -w0' |
            jq -Rs . |
            (cd "$secrets" && sops set --value-stdin "sops/$host.yaml" '["keys"]["secureboot"]')
        git -C "$secrets" add "sops/$host.yaml"
        green "Commit nix-secrets. Restore with: sops -d --extract '[\"keys\"][\"secureboot\"]' sops/$host.yaml | base64 -d | tar -tz"
    fi
    # Only the db key is needed to sign rebuilds. PK and KEK change what the
    # firmware trusts, so they stay in sops and secure-boot-enroll brings them
    # back while it runs
    if [ "$owner_keys_here" = 1 ] &&
        yes_or_no "Remove the PK and KEK private keys from $host (kept in sops)?"; then
        for k in PK/PK.key KEK/KEK.key; do
            backed_up=$(cd "$secrets" &&
                sops -d --extract '["keys"]["secureboot"]' "sops/$host.yaml" |
                base64 -d | tar -xzO "./keys/$k" | sha256sum)
            on_host=$(host_run sudo cat "/var/lib/sbctl/keys/$k" | sha256sum)
            if [ "$backed_up" != "$on_host" ]; then
                red "sops/$host.yaml doesn't hold the same keys/$k as $host, keeping it. Back up again first"
                exit 1
            fi
        done
        host_run 'for d in /var/lib/sbctl /persist/var/lib/sbctl; do
            sudo rm -f "$d/keys/PK/PK.key" "$d/keys/KEK/KEK.key"
        done'
        green "Removed. Restore them from sops with: just secure-boot-enroll $host"
    fi

# NOTE: The firmware must be in Secure Boot setup mode. Without MICROSOFT=1,
# sbctl refuses if the TPM event log shows option ROMs that need Microsoft's keys

# Enroll HOST's Secure Boot keys in its firmware
[group("admin")]
secure-boot-enroll HOST="" MICROSOFT="0":
    #!/usr/bin/env bash
    set -euo pipefail
    source {{ HELPERS_PATH }}
    source {{ nix_config_dir }}/scripts/host-run.sh
    target_host "{{ HOST }}"
    secrets=${NIX_SECRETS_DIR:-../nix-secrets}
    if [ -z "${SOPS_AGE_KEY_CMD:-}" ] && command -v sops-age-identity >/dev/null; then
        SOPS_AGE_KEY_CMD=$(command -v sops-age-identity)
        export SOPS_AGE_KEY_CMD
    fi
    host_run -t 'sudo sbctl status && sudo sbctl verify'
    if ! host_run sudo test -e /var/lib/sbctl/keys/PK/PK.key; then
        green "Putting the PK and KEK private keys back on $host from sops while enrolling"
        (cd "$secrets" && sops -d --extract '["keys"]["secureboot"]' "sops/$host.yaml") |
            base64 -d |
            host_run sudo tar -xz -C /var/lib/sbctl ./keys/PK/PK.key ./keys/KEK/KEK.key
        trap 'host_run sudo rm -f /var/lib/sbctl/keys/PK/PK.key /var/lib/sbctl/keys/KEK/KEK.key' EXIT
    fi
    flags=""
    [ "{{ MICROSOFT }}" = 1 ] && flags="--microsoft"
    host_run -t "sudo sbctl enroll-keys $flags"
    echo "Now reboot $host, turn on Secure Boot in its firmware, then check: bootctl status"
