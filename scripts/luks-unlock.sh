#!/usr/bin/env bash
# Unlock a host's LUKS disk over initrd SSH, with the passphrase read from
# nix-secrets sops/luks.yaml. That file is only encrypted to the YubiKeys, so
# this needs a plugged-in YubiKey and its PIN.
#
# usage: scripts/luks-unlock.sh store HOST   save HOST's passphrase
#        scripts/luks-unlock.sh unlock HOST  wait for HOST's prompt and unlock it
# env:   NIX_SECRETS_DIR (../nix-secrets), HELPERS_PATH (introdus helpers.sh),
#        UNLOCK_WAIT (180), seconds to wait for the prompt, and then for the boot
#
# unlock uses the HOST-unlock ssh entry. The passphrase is only sent to a host
# that shows an initrd key pinned in nix-secrets (keys/HOST/initrd*.pub).
set -euo pipefail

NIX_SECRETS_DIR=$(realpath "${NIX_SECRETS_DIR:-../nix-secrets}")
export NIX_SECRETS_DIR
# shellcheck disable=SC1090
source "${HELPERS_PATH:?HELPERS_PATH must point to introdus helpers.sh}"
if [ -z "${SOPS_AGE_KEY_CMD:-}" ] && command -v sops-age-identity >/dev/null; then
    SOPS_AGE_KEY_CMD=$(command -v sops-age-identity)
    export SOPS_AGE_KEY_CMD
fi

action=${1:?usage: luks-unlock.sh store|unlock HOST}
host=${2:?usage: luks-unlock.sh store|unlock HOST}
wait_secs=${UNLOCK_WAIT:-180}
file=sops/luks.yaml

function die() {
    red "$1" >&2
    exit 1
}

# The rule goes first, so a broader rule can't add other recipients
function add_creation_rule() {
    local rule='.creation_rules[] | select(.path_regex == "^sops/luks\.yaml$")'
    [ -z "$(yq "$rule" .sops.yaml)" ] || return 0
    local names
    mapfile -t names < <(yq '.keys.users[] | select(anchor == "yk_*") | anchor' .sops.yaml)
    [ "${#names[@]}" -gt 0 ] || die "No yk_* keys in .sops.yaml, run just sops-add-yubikey first"
    green "Adding a rule for $file to .sops.yaml: ${names[*]}"
    yq -i '.creation_rules = [{"path_regex": "^sops/luks\.yaml$", "key_groups": [{"age": []}]}] + .creation_rules' .sops.yaml
    local i
    for i in "${!names[@]}"; do
        name=${names[$i]} yq -i ".creation_rules[0].key_groups[0].age[$i] alias = strenv(name)" .sops.yaml
    done
}

function store() {
    cd "$NIX_SECRETS_DIR"
    local pass again
    read -rsp "LUKS passphrase of $host: " pass && echo
    read -rsp "Again: " again && echo
    [ -n "$pass" ] || die "Empty passphrase"
    [ "$pass" = "$again" ] || die "They don't match"
    add_creation_rule
    if [ -e "$file" ]; then
        printf %s "$pass" | jq -Rs . | sops set --value-stdin "$file" "[\"$host\"]"
    else
        # Encrypting a new file only needs the public keys, not the YubiKey
        printf %s "$pass" | jq -Rs --arg host "$host" '{($host): .}' |
            sops encrypt --filename-override "$file" --input-type json --output-type yaml >"$file.new"
        mv "$file.new" "$file"
    fi
    git add "$file" .sops.yaml
    green "Stored. Commit nix-secrets, then unlock with: just unlock $host"
}

# Value of an option in the HOST-unlock ssh entry
function ssh_option() {
    awk -v opt="$1" '$1 == opt { print $2; exit }' <<<"$ssh_config"
}

function scan_keys() {
    ssh-keyscan -T 5 "$@" -p "$(ssh_option port)" "$(ssh_option hostname)" 2>/dev/null
}

# What answers on the host's ssh port: initrd, system or nothing. The host key
# tells them apart, and reading it needs no login (and no touch).
function probe() {
    local types out keys key
    types=$(awk '{ print $1 }' <<<"$pinned" | sort -u | paste -sd,)
    out=$(scan_keys -t "$types") || true
    # A system without a key of the pinned type only answers with its version
    if [ -n "$out" ] && ! grep -qv '^#' <<<"$out"; then
        out=$(scan_keys) || true
    fi
    keys=$(awk 'NF && !/^#/ { print $2, $3 }' <<<"$out")
    [ -n "$keys" ] || { echo nothing && return; }
    # Kept for error messages: an initrd whose key isn't pinned looks like the system
    awk '{ print $1 }' <<<"$keys" | sort -u | paste -sd, >"$seen_file"
    while read -r key; do
        if grep -qxF "$key" <<<"$pinned"; then
            echo initrd && return
        fi
    done <<<"$keys"
    echo system
}

function wait_for() {
    local end=$((SECONDS + wait_secs))
    state=$(probe)
    while [ "$state" != "$1" ] && [ "$SECONDS" -lt "$end" ]; do
        sleep 2
        state=$(probe)
    done
    [ "$state" = "$1" ]
}

# Types the passphrase once the password agent has asked for it, so it is never
# echoed. ssh asks for its own PIN on the terminal, not through this pipe.
function send_passphrase() {
    local out="" c
    coproc SSH {
        ssh -tt -o ControlMaster=no -o ControlPath=none -o StrictHostKeyChecking=yes "$host-unlock"
    }
    local from=${SSH[0]} to=${SSH[1]} pid=$SSH_PID
    while IFS= read -rN1 -t "$wait_secs" -u "$from" c; do
        out+=$c
        case ${out,,} in
        *"enter passphrase"*:)
            printf '%s\n' "$1" >&"$to"
            # The agent quits after one answer, which ends the connection
            cat <&"$from" >/dev/null
            wait "$pid" || true
            return 0
            ;;
        *"token pin"*:)
            kill "$pid"
            die "$host asks for a YubiKey PIN, not the passphrase. Turn on luksAbsentKey there"
            ;;
        esac
    done
    wait "$pid" || true
    printf '%s\n' "$out" >&2
    die "$host didn't ask for the passphrase"
}

# A host at its unlock prompt with a key this machine hasn't pinned looks the
# same as the booted system
function unpinned_hint() {
    local types
    types=$(awk '{ print $1 }' <<<"$pinned" | sort -u | paste -sd, -)
    echo "If it is at its unlock prompt, its initrd key isn't pinned here: it shows $(cat "$seen_file"), pinned is $types. Add the new keys/$host/initrd*.pub to nix-secrets and rebuild this machine"
}

function unlock() {
    local ssh_config pinned known state pass seen_file
    ssh_config=$(ssh -G "$host-unlock")
    known=$(ssh_option userknownhostsfile)
    known=${known/#\~/$HOME}
    pinned=$(ssh-keygen -F "$host-unlock" -f "$known" 2>/dev/null | awk '!/^#/ { print $2, $3 }') || true
    [ -n "$pinned" ] || die "No pinned initrd key for $host-unlock. Add keys/$host/initrd.pub to nix-secrets and rebuild this machine"

    seen_file=$(mktemp)
    trap 'rm -f "$seen_file"' EXIT
    state=$(probe)
    [ "$state" != system ] || die "$host is already up (or not rebooted yet). $(unpinned_hint)"
    if [ "$state" = nothing ]; then
        blue "Waiting for $host's unlock prompt"
        if ! wait_for initrd; then
            [ "$state" != system ] || die "$host didn't reach its unlock prompt in ${wait_secs}s. $(unpinned_hint)"
            die "$host didn't reach its unlock prompt in ${wait_secs}s"
        fi
    fi

    blue "Decrypting $host's passphrase, the YubiKey may ask for its PIN and a touch"
    pass=$(cd "$NIX_SECRETS_DIR" && sops decrypt --extract "[\"$host\"]" "$file") ||
        die "No passphrase for $host in $file, or it can't be decrypted. Store it with: just luks-passphrase $host"
    blue "Logging in to $host-unlock, the YubiKey may ask for another touch"
    send_passphrase "$pass"
    unset pass

    blue "Passphrase sent, waiting for $host to boot"
    wait_for system || die "$host isn't up after ${wait_secs}s (still locked if the passphrase is wrong). Last seen: $state"
    green "$host is unlocked"
}

case $action in
store | unlock) "$action" ;;
*) die "Unknown action $action" ;;
esac
