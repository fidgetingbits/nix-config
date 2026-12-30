#!/usr/bin/env bash
# Enroll a host's TPM-held keys once its full config is running.
#
# 1. Waits for the keygen units, then copies the public keys into nix-secrets
#    (just tpm-pubkeys) and creates the nix signing key if the host offloads
#    builds and doesn't have one yet.
# 2. Commits nix-secrets and rebuilds the host, so it uses those keys.
# 3. Names the hosts that must be rebuilt to accept them, and offers
#    just oath-keys when the host backs up to oath.
# 4. With tpmSopsKey, makes the TPM key the host's sops recipient
#    (just sops-tpm-recipient), commits, and rebuilds the host again.
#
# Every step asks first and can be skipped, so after a failure re-run it and
# skip what already worked.
#
# usage: scripts/tpm-enroll.sh [HOST]  (asks before using this machine)
# env:   NIX_SECRETS_DIR (../nix-secrets), HELPERS_PATH and HOST_RUN_PATH (introdus helpers.sh, host-run.sh)
set -euo pipefail

secrets=${NIX_SECRETS_DIR:-../nix-secrets}
# shellcheck disable=SC1090
source "${HELPERS_PATH:?HELPERS_PATH must point to introdus helpers.sh}"
# shellcheck disable=SC1090
source "${HOST_RUN_PATH:?HOST_RUN_PATH must point to introdus host-run.sh}"
host="" # set by target_host
target_host "${1:-}"
if [ -z "${SOPS_AGE_KEY_CMD:-}" ] && command -v sops-age-identity >/dev/null; then
    SOPS_AGE_KEY_CMD=$(command -v sops-age-identity)
    export SOPS_AGE_KEY_CMD
fi

# Facts about the host's config, from its own lock
function host_facts() {
    lock=()
    [ -e "locks/$host.lock" ] && lock=(--reference-lock-file "locks/$host.lock")
    nix eval --json --impure "${lock[@]}" \
        ".#nixosConfigurations.$host.config" --apply '
        c: let ns = c.fidgetingbits; in {
          sshKeys = ns.tpmSshKeys.enable;
          sopsKey = ns.tpmSopsKey.enable or false;
          offloads = ns.distributed-builds.enable or false;
          builders = map (m: m.hostName) c.nix.buildMachines;
          borgServer = if ns.services.backup.enable then ns.services.backup.borgServer else null;
        }'
}

function fact() {
    jq -r "$1" <<<"$facts"
}

function commit_secrets() {
    if ! git -C "$secrets" diff --cached --quiet && yes_or_no "Commit nix-secrets ($1)?"; then
        git -C "$secrets" commit -qm "$1"
    fi
    if [ -n "$(git -C "$secrets" log --oneline '@{u}..' 2>/dev/null)" ] && yes_or_no "Push nix-secrets?"; then
        git -C "$secrets" push -q
    fi
}

function rebuild() {
    if yes_or_no "Update nix-secrets in $host's lock and rebuild $host?"; then
        just update-nix-secrets "$host"
        just rebuild "$host"
    fi
}

green "Reading $host's config"
facts=$(host_facts)
if [ "$(fact .sshKeys)" != true ] && [ "$(fact .sopsKey)" != true ]; then
    red "$host enables neither tpmSshKeys nor tpmSopsKey, nothing to enroll"
    exit 1
fi

# shellcheck disable=SC2029
if ! host_run test -e /dev/tpmrm0; then
    red "$host has no /dev/tpmrm0. Check that the TPM is enabled in its firmware"
    exit 1
fi

green "Checking $host's keygen units"
# shellcheck disable=SC2016
failed=$(host_run 'for u in $(systemctl list-units --all --plain --no-legend "tpm-ssh-keygen-*" sops-tpm-keygen.service | cut -d" " -f1); do systemctl is-active -q "$u" || echo "$u"; done')
if [ -n "$failed" ]; then
    red "Not finished on $host: $failed"
    echo "See on $host: journalctl -b -u '${failed%% *}'"
    exit 1
fi

had_sops_pub=0
[ -e "$secrets/keys/$host/tpm/sops-age.pub" ] && had_sops_pub=1

if yes_or_no "Copy $host's TPM public keys into nix-secrets (just tpm-pubkeys)?"; then
    just tpm-pubkeys "$host"
fi
if [ "$(fact .offloads)" = true ] && [ ! -e "$secrets/keys/$host/nix-signing.pub" ] &&
    yes_or_no "Create $host's nix signing key (just nix-signing-key)?"; then
    just nix-signing-key "$host"
fi
commit_secrets "feat: TPM keys for $host"
rebuild
facts=$(host_facts)

# Hosts that only accept the new keys once they're rebuilt
others=()
server=$(fact '.borgServer // empty')
if [ -n "$server" ]; then
    if [ "$server" = oath ]; then
        if yes_or_no "Write the new backup key to oath (just oath-keys)?"; then
            just oath-keys
        fi
    else
        others+=("$server")
    fi
fi
mapfile -t builders < <(fact '.builders[]')
others+=("${builders[@]}")
if [ "${#others[@]}" -gt 0 ]; then
    yellow "Rebuild these so they accept $host's keys: ${others[*]}"
    echo "  for h in ${others[*]}; do just update-nix-secrets \$h && just rebuild \$h; done"
fi

if [ "$(fact .sopsKey)" = true ]; then
    [ "$had_sops_pub" = 1 ] && yellow "$host already had a sops TPM key; repeating the rekey is safe"
    # The sops key only exists once the host runs a config with tpmSopsKey,
    # which may have been the rebuild above
    if [ ! -e "$secrets/keys/$host/tpm/sops-age.pub" ] &&
        yes_or_no "No sops-age.pub for $host yet. Fetch it now (just tpm-pubkeys)?"; then
        just tpm-pubkeys "$host"
        commit_secrets "feat: sops TPM key for $host"
        rebuild
    fi
    if yes_or_no "Make $host's TPM key its sops recipient and rekey (YubiKey)?"; then
        just sops-tpm-recipient "$host"
    fi
    git -C "$secrets" add -u
    commit_secrets "chore: $host sops recipient is its TPM key"
    rebuild
fi

green "$host is enrolled"
