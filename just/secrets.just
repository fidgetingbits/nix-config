# sops and nix-secrets recipes that go with our modules. The rest are in introdus

# NOTE: Run after `just tpm-pubkeys HOST` is committed and HOST was rebuilt
# with it, so the host already reads the TPM key. See docs/tpm-ssh-keys.md

# Make HOST's TPM-sealed age key its sops recipient and rekey every file
[group("secrets")]
sops-tpm-recipient HOST="":
    #!/usr/bin/env bash
    set -euo pipefail
    source {{ HELPERS_PATH }}
    source {{ HOST_RUN_PATH }}
    target_host "{{ HOST }}"
    secrets=${NIX_SECRETS_DIR:-../nix-secrets}
    export NIX_SECRETS_DIR="$secrets" SOPS_FILE="$secrets/.sops.yaml"
    if [ -z "${SOPS_AGE_KEY_CMD:-}" ] && command -v sops-age-identity >/dev/null; then
        SOPS_AGE_KEY_CMD=$(command -v sops-age-identity)
        export SOPS_AGE_KEY_CMD
    fi
    pub="$secrets/keys/$host/tpm/sops-age.pub"
    [ -s "$pub" ] || { echo "No $pub, run just tpm-pubkeys $host first" >&2; exit 1; }
    host_run sudo test -s /run/sops-age/key || {
        echo "$host has no unsealed key in /run/sops-age, rebuild it first" >&2
        exit 1
    }
    # Check that this machine can rekey before changing .sops.yaml
    (cd "$secrets" && sops -d "sops/$host.yaml" >/dev/null) || {
        echo "Can't decrypt sops/$host.yaml here (YubiKey plugged in? SOPS_AGE_KEY_CMD set?)" >&2
        exit 1
    }
    sops_update_age_key hosts "$host" "$(cat "$pub")"
    failed=()
    cd "$secrets"
    shopt -s nullglob
    for f in sops/*; do
        sops updatekeys -y "$f" || failed+=("$f")
    done
    if [ "${#failed[@]}" -gt 0 ]; then
        echo "Not rekeyed: ${failed[*]}. Fix and run this again (it's safe to repeat)" >&2
        exit 1
    fi
    echo "Commit nix-secrets, then rebuild $host and check that its secrets are still in /run/secrets"

# NOTE: Builders accept paths signed by this key, so the builder user doesn't
# need to be trusted. Rebuild the host and its builders afterwards.

# Make a nix signing key for a host that offloads builds (sops + nix-secrets pub)
[group("secrets")]
nix-signing-key HOST="":
    #!/usr/bin/env bash
    set -euo pipefail
    source {{ HELPERS_PATH }}
    source {{ HOST_RUN_PATH }}
    target_host "{{ HOST }}"
    secrets=${NIX_SECRETS_DIR:-../nix-secrets}
    pub="$secrets/keys/$host/nix-signing.pub"
    [ -e "$pub" ] && { echo "$pub already exists" >&2; exit 1; }
    key=$(nix key generate-secret --key-name "$host-1")
    (cd "$secrets" && sops --set "$(jq -rn --arg k "$key" '"[\"keys\"][\"nix-signing\"] " + ($k | tojson)')" "sops/$host.yaml")
    mkdir -p "$(dirname "$pub")"
    echo "$key" | nix key convert-secret-to-public >"$pub"
    git -C "$secrets" add "keys/$host/nix-signing.pub" "sops/$host.yaml"
    echo "Wrote $pub. Commit in nix-secrets, then rebuild $host and its builders"

# NOTE: The peer can't connect until the server is rebuilt with this key and the
# peer has it too. See wireguard.presharedKeyPeers.

# Make, or show again, a WireGuard pre-shared key for a peer without Rosenpass (e.g. a phone)
[group("secrets")]
wg-psk PEER SERVER="ooze":
    #!/usr/bin/env bash
    set -euo pipefail
    source {{ HELPERS_PATH }}
    cd "${NIX_SECRETS_DIR:-../nix-secrets}"
    file="sops/{{ SERVER }}.yaml"
    entry='["keys"]["wireguard"]["psk"]["{{ PEER }}"]'
    if [ -z "${SOPS_AGE_KEY_CMD:-}" ] && command -v sops-age-identity >/dev/null; then
        SOPS_AGE_KEY_CMD=$(command -v sops-age-identity)
        export SOPS_AGE_KEY_CMD
    fi
    # Keys in sops files aren't encrypted, so this doesn't need the YubiKey
    if grep -A20 '^ *psk:' "$file" | grep -q '^ *{{ PEER }}:' && yes_or_no "{{ PEER }} already has a key on {{ SERVER }}. Keep it?"; then
        psk=$(sops -d --extract "$entry" "$file")
    else
        psk=$(head -c 32 /dev/urandom | base64)
        printf %s "$psk" | jq -Rs . | sops set --value-stdin "$file" "$entry"
        git add "$file"
        green "Commit nix-secrets, add {{ PEER }} to wireguard.presharedKeyPeers on {{ SERVER }} and rebuild it"
    fi
    if yes_or_no "Show the key on screen, to enter it on {{ PEER }}?"; then
        # Plain text in the QR code: scan it with a normal QR reader, not the WireGuard app
        printf %s "$psk" | nix-shell -p qrencode --run 'qrencode -t ansiutf8'
        echo "$psk"
    fi
