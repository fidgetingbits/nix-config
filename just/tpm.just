# TPM-held machine keys

# NOTE: Modules start using a TPM key (and servers authorize it) once its .pub
# is committed. See docs/tpm-ssh-keys.md
# Copy the public halves of a host's TPM-held keys into nix-secrets keys/HOST/tpm/
[group("admin")]
tpm-pubkeys HOST="":
    #!/usr/bin/env bash
    set -euo pipefail
    source {{ HELPERS_PATH }}
    source {{ nix_config_dir }}/scripts/host-run.sh
    target_host "{{ HOST }}"
    secrets=${NIX_SECRETS_DIR:-../nix-secrets}
    dest=$secrets/keys/$host/tpm
    mkdir -p "$dest"
    keys=$(host_run "sudo sh -c 'for f in /persist/etc/ssh/tpm/*/key.pub /etc/ssh/tpm/*/key.pub; do [ -e \"\$f\" ] && echo \"\$(basename \$(dirname \$f)) \$(cat \$f)\"; done; for f in /persist/etc/sops/tpm/age.pub /etc/sops/tpm/age.pub; do [ -e \"\$f\" ] && echo \"sops-age \$(cat \$f)\"; done; true'")
    if [ -z "$keys" ]; then
        echo "No TPM keys on $host yet. Check on $host: systemctl status 'tpm-ssh-keygen-*'"
        exit 1
    fi
    while read -r name key; do
        echo "$key" >"$dest/$name.pub"
        echo "$host: $name -> $dest/$name.pub"
    done <<<"$keys"
    git -C "$secrets" add "keys/$host/tpm"
    echo "Commit them in nix-secrets, then run just update-nix-secrets for this host and its backup servers"

# NOTE: Run once the host's full config is running. Asks before each step, so
# it can be re-run. See docs/tpm-ssh-keys.md

# Enroll a host's TPM keys: pubkeys, signing key, sops recipient, rebuilds
[group("admin")]
tpm-enroll HOST="":
    {{ nix_config_dir }}/scripts/tpm-enroll.sh "{{ HOST }}"

# Run by bootstrap-nixos after the first full rebuild
[group("admin")]
post-bootstrap HOST="": (tpm-enroll HOST)

# NOTE: Each host may only run borg serve on its own repo; lines outside the
# marked block are kept. See scripts/oath-keys.sh

# Write TPM backup keys from nix-secrets to oath's authorized_keys (--dry-run to preview)
[group("admin")]
oath-keys *ARGS:
    SECRETS_DIR=${NIX_SECRETS_DIR:-../nix-secrets} {{ nix_config_dir }}/scripts/oath-keys.sh {{ ARGS }}
