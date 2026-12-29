set allow-duplicate-variables

import 'just/base.just'

private_hosts := "twig"

export HELPERS_PATH := justfile_directory() + "/../introdus/pkgs/introdus-helpers/helpers.sh"

# Update commonly changing flakes and prep for a build
[private]
rebuild-pre HOST=`hostname`:
    just update-neovim-flake-inputs && \
    just update-nix-secrets {{ HOST }} && \
    just update {{ HOST }} nix-assets && \
    just update {{ HOST }} fidgetingvim && \
    just update {{ HOST }} nix-index-database && \
    just update {{ HOST }} introdus && \
    just update {{ HOST }} introdus-git
    git add --intent-to-add .

[group("dev")]
update-neovim-flake-inputs:
    cd ~/dev/nix/config/neovim && nix flake update introdus

# Update all flake inputs for the specified host or the current host if none specified
[group("update")]
update HOST=`hostname` *INPUT: (guard-private-host HOST)
    #!/usr/bin/env bash
    nix flake update \
        --reference-lock-file locks/{{ HOST }}.lock \
        --timeout 5 \
        --output-lock-file locks/{{ HOST }}.lock \
        {{ INPUT }}
    # If no INPUT (ie: regular just update), re-update unstable with our PRs/patches
    [ -z "{{ INPUT }}" ] && scripts/patch-nixpkgs.sh {{ HOST }} || true

# Update current systems flake lock and then copy to every other host
[group("update")]
update-all:
    #!/usr/bin/env bash
    HOST=$(hostname)
    just update
    for lock in $(ls locks/); do
        host_name="${lock%.lock}"
        skip=0
        for priv in {{ private_hosts }}; do
            [ "$host_name" = "$priv" ] && skip=1 && break
        done
        [ "$skip" -eq 1 ] && continue
        cp locks/$HOST.lock locks/$lock 2>/dev/null || true
    done

# Update and then rebuild
[group("building")]
upgrade: update rebuild

# Generate a new age key
[group("secrets")]
age-key:
    nix-shell -p age --run "age-keygen"

# Update nix-secrets flake
[group("update")]
update-nix-secrets HOST=`hostname`:
    @(cd ../nix-secrets 2>/dev/null && git fetch && git rebase > /dev/null || echo "Push your nix-secrets changes") || true
    @just update {{ HOST }} nix-secrets

# Build an iso image for installing new systems and create a symlink for qemu usage
[group("building")]
iso HOST=`hostname`:
    # If we dont remove this folder, libvirtd VM doesnt run with the new iso
    rm -rf result
    nix build \
        --impure \
        .#nixosConfigurations.iso.config.system.build.isoImage \
        --reference-lock-file locks/{{ HOST }}.lock \
        && ln -sf result/iso/*.iso latest_{{ HOST }}.iso
    echo "Built latest_{{ HOST }}.iso"

# Install the latest iso to a flash drive
[group("building")]
iso-install DRIVE HOST=`hostname`:
    just iso {{ HOST }}
    sudo dd if=$(eza --sort changed result/iso/*.iso | tail -n1) of={{ DRIVE }} bs=4M status=progress oflag=sync

#
# ========== Nix-Secrets manipulation recipes ==========
#

# NOTE: Run after `just tpm-pubkeys HOST` is committed and HOST was rebuilt
# with it, so the host already reads the TPM key. See docs/tpm-ssh-keys.md

# Make HOST's TPM-sealed age key its sops recipient and rekey every file
[group("secrets")]
sops-tpm-recipient HOST:
    #!/usr/bin/env bash
    set -euo pipefail
    source {{ HELPERS_PATH }}
    secrets=${NIX_SECRETS_DIR:-../nix-secrets}
    export NIX_SECRETS_DIR="$secrets" SOPS_FILE="$secrets/.sops.yaml"
    if [ -z "${SOPS_AGE_KEY_CMD:-}" ] && command -v sops-age-identity >/dev/null; then
        SOPS_AGE_KEY_CMD=$(command -v sops-age-identity)
        export SOPS_AGE_KEY_CMD
    fi
    pub="$secrets/keys/{{ HOST }}/tpm/sops-age.pub"
    [ -s "$pub" ] || { echo "No $pub, run just tpm-pubkeys {{ HOST }} first" >&2; exit 1; }
    ssh {{ HOST }} sudo test -s /run/sops-age/key || {
        echo "{{ HOST }} has no unsealed key in /run/sops-age, rebuild it first" >&2
        exit 1
    }
    # Check that this machine can rekey before changing .sops.yaml
    (cd "$secrets" && sops -d "sops/{{ HOST }}.yaml" >/dev/null) || {
        echo "Can't decrypt sops/{{ HOST }}.yaml here (YubiKey plugged in? SOPS_AGE_KEY_CMD set?)" >&2
        exit 1
    }
    sops_update_age_key hosts "{{ HOST }}" "$(cat "$pub")"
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
    echo "Commit nix-secrets, then rebuild {{ HOST }} and check that its secrets are still in /run/secrets"

# NOTE: Without FILE, generates a new identity on the plugged-in key. Sets the
# yk_NAME anchor in .sops.yaml. If NAME already exists, it rekeys every file to
# the new identity and then drops the old one.

# Add or replace a YubiKey's age identity in nix-secrets keys/yubikeys/age-fido2.txt
[group("secrets")]
sops-add-yubikey NAME FILE="":
    #!/usr/bin/env bash
    set -euo pipefail
    source {{ HELPERS_PATH }}
    secrets=${NIX_SECRETS_DIR:-../nix-secrets}
    export NIX_SECRETS_DIR="$secrets" SOPS_FILE="$secrets/.sops.yaml"
    dest="$secrets/keys/yubikeys/age-fido2.txt"
    header="# yubikey: {{ NAME }}"
    src="{{ FILE }}"
    if [ -z "$src" ]; then
        src=$(mktemp)
        trap 'rm -f "$src"' EXIT
        age-plugin-fido2-hmac -g >"$src"
    fi
    grep -q '^AGE-PLUGIN-FIDO2-HMAC-' "$src" || { echo "No identity in $src" >&2; exit 1; }
    recipient=$(grep -o 'age1pq1[a-z0-9]*' "$src" || grep -o 'age1[a-z0-9]*' "$src" | head -1)
    mkdir -p "$(dirname "$dest")"
    touch "$dest"
    replacing=$(grep -cxF "$header" "$dest" || true)
    { echo "$header"; cat "$src"; } >>"$dest"
    sops_update_age_key users "yk_{{ NAME }}" "$recipient"
    if [ "$replacing" -gt 0 ]; then
        # Decrypting still works with the old identity, which stays until here
        (cd "$secrets" && shopt -s nullglob && for f in sops/*; do sops updatekeys -y "$f"; done)
        # Drop the older blocks for NAME, keep the one just added (the last)
        awk -v h="$header" '
            /^# yubikey: / { n++; name[n] = $0 } { line[NR] = $0; blk[NR] = n }
            END {
                for (b = 1; b <= n; b++) if (name[b] == h) last = b
                for (i = 1; i <= NR; i++) if (!(name[blk[i]] == h && blk[i] != last)) print line[i]
            }' "$dest" >"$dest.new" && mv "$dest.new" "$dest"
    fi
    git -C "$secrets" add "keys/yubikeys/age-fido2.txt" .sops.yaml
    [ "$replacing" -gt 0 ] && git -C "$secrets" add sops
    echo "yk_{{ NAME }} is now $recipient"

# NOTE: Builders accept paths signed by this key, so the builder user doesn't
# need to be trusted. Rebuild the host and its builders afterwards.

# Make a nix signing key for a host that offloads builds (sops + nix-secrets pub)
[group("secrets")]
nix-signing-key HOST:
    #!/usr/bin/env bash
    set -euo pipefail
    secrets=${NIX_SECRETS_DIR:-../nix-secrets}
    pub="$secrets/keys/{{ HOST }}/nix-signing.pub"
    [ -e "$pub" ] && { echo "$pub already exists" >&2; exit 1; }
    key=$(nix key generate-secret --key-name "{{ HOST }}-1")
    (cd "$secrets" && sops --set "$(jq -rn --arg k "$key" '"[\"keys\"][\"nix-signing\"] " + ($k | tojson)')" "sops/{{ HOST }}.yaml")
    mkdir -p "$(dirname "$pub")"
    echo "$key" | nix key convert-secret-to-public >"$pub"
    git -C "$secrets" add "keys/{{ HOST }}/nix-signing.pub" "sops/{{ HOST }}.yaml"
    echo "Wrote $pub. Commit in nix-secrets, then rebuild {{ HOST }} and its builders"

# Update sops keys in nix-secrets repo
[group("secrets")]
sops-rekey:
    #!/usr/bin/env bash
    cd ${NIX_SECRETS_DIR:-../nix-secrets} && for file in $(ls sops/*); do \
      sops updatekeys -y $file; \
    done

# Update all keys in sops/*.yaml files in nix-secrets to match the creation rules keys
[group("secrets")]
rekey: sops-rekey
    cd ${NIX_SECRETS_DIR:-../nix-secrets} && \
      (pre-commit run --all-files || true) && \
      git add -u && (git commit -nm "chore: rekey" || true) && git push

# Update an age key anchor or add a new one
[group("secrets")]
sops-update-age-key FIELD KEYNAME KEY:
    #!/usr/bin/env bash
    source {{ HELPERS_PATH }}
    sops_update_age_key {{ FIELD }} {{ KEYNAME }} {{ KEY }}

# Update an existing user age key anchor or add a new one
[group("secrets")]
sops-update-user-age-key USER HOST KEY:
    just sops-update-age-key users {{ USER }}_{{ HOST }} {{ KEY }}

# Update an existing host age key anchor or add a new one
[group("secrets")]
sops-update-host-age-key HOST KEY:
    just sops-update-age-key hosts {{ HOST }} {{ KEY }}

# Automatically create creation rules entries for a <host>.yaml file for host-specific secrets
[group("secrets")]
sops-add-host-creation-rules USER HOST:
    #!/usr/bin/env bash
    source {{ HELPERS_PATH }}
    sops_add_host_creation_rules "{{ USER }}" "{{ HOST }}"

# Automatically create creation rules entries for a shared.yaml file for shared secrets
[group("secrets")]
sops-add-shared-creation-rules USER HOST:
    #!/usr/bin/env bash
    source {{ HELPERS_PATH }}
    sops_add_shared_creation_rules "{{ USER }}" "{{ HOST }}"

# Automatically add the host and user keys to creation rules for shared.yaml and <host>.yaml
[group("secrets")]
sops-add-creation-rules USER HOST:
    just sops-add-host-creation-rules {{ USER }} {{ HOST }} && \
    just sops-add-shared-creation-rules {{ USER }} {{ HOST }}

#
# ========== Talon recipes ==========
#

# Add a talon beta linux URL hash to talon-versions.json
[group("talon")]
talon-linux URL:
    just talon linux {{ URL }}

# Automatically add a new talon version to the talon-versions.json file
[group("talon")]
talon OS URL:
    cd ../nix-secrets && \
    if grep {{ URL }} talon-versions.json; then \
      echo "URL already exists in talon-versions.json"; \
      exit 1; \
    fi && \
    sha256=$(nix-prefetch-url --unpack {{ URL }}) && \
    jq --arg url "{{ URL }}" \
       --arg sha "$sha256" \
       '.["talon-{{ OS }}-beta"] = {"url": $url, "sha256": ("sha256:" + $sha)}' \
       talon-versions.json > temp.json && \
    mv temp.json talon-versions.json && \
    git add talon-versions.json && \
    git commit -nm "chore: update talon-{{ OS }}-beta" && \
    git push

#
# ========= Admin Recipes ==========
#

# Pin the current nixos generation of a host to the systemd-boot loader menu
[group("admin")]
pin HOST=`hostname`:
    pin-systemd-boot-entry {{ HOST }}

# Copy all the config files to the remote host
[group("admin")]
sync USER HOST PATH:
    rsync -av --filter=':- .gitignore' -e "ssh -l {{ USER }} -oport=10022" . {{ USER }}@{{ HOST }}:{{ PATH }}/nix-config

# Turn off mdadm raid5 resync that inhibits restart from nixos-anywhere during boot
[group("admin")]
turn-off-raid-resync:
    ssh aa@myth "sudo /bin/sh -c 'echo frozen > /sys/block/md127/md/sync_action; \
        echo none > /sys/block/md127/md/resync_start; \
        echo idle > /sys/block/md127/md/sync_action'"

# Generate remote facter.json and add it to the repo. Mostly for migrating hosts. Use nixos-bootstrap otherwise
[group("admin")]
facter HOST:
    #!/usr/bin/env bash
    if ssh {{ HOST }} "sudo /bin/sh -c 'nix run --option experimental-features \"nix-command flakes\" nixpkgs#nixos-facter -- -o facter.json' && sudo chmod 644 facter.json" && \
    scp {{ HOST }}:/home/$USER/facter.json hosts/{{ HOST }}/ && \
    chown $USER:$(id -g) hosts/{{ HOST }}/facter.json; then
        if ! grep facter .gitattributes | grep -q crypt; then
            echo "WARNING: You are potentially exposing your facter.json file publicly. Add a git-crypt entry to .gitattributes"
            exit 0
        else
            echo "Added and generated hosts/{{ HOST }}/facter.json"
            git add hosts/{{ HOST }}/facter.json
        fi
    fi

# NOTE: Modules start using a TPM key (and servers authorize it) once its .pub
# is committed. See docs/tpm-ssh-keys.md
# Copy the public halves of a host's TPM-held keys into nix-secrets keys/HOST/tpm/
[group("admin")]
tpm-pubkeys HOST:
    #!/usr/bin/env bash
    set -euo pipefail
    secrets=../nix-secrets
    dest=$secrets/keys/{{ HOST }}/tpm
    mkdir -p "$dest"
    keys=$(ssh {{ HOST }} "sudo sh -c 'for f in /persist/etc/ssh/tpm/*/key.pub /etc/ssh/tpm/*/key.pub; do [ -e \"\$f\" ] && echo \"\$(basename \$(dirname \$f)) \$(cat \$f)\"; done; for f in /persist/etc/sops/tpm/age.pub /etc/sops/tpm/age.pub; do [ -e \"\$f\" ] && echo \"sops-age \$(cat \$f)\"; done; true'")
    if [ -z "$keys" ]; then
        echo "No TPM keys on {{ HOST }} yet. Check: ssh {{ HOST }} systemctl status 'tpm-ssh-keygen-*'"
        exit 1
    fi
    while read -r name key; do
        echo "$key" >"$dest/$name.pub"
        echo "{{ HOST }}: $name -> $dest/$name.pub"
    done <<<"$keys"
    git -C "$secrets" add "keys/{{ HOST }}/tpm"
    echo "Commit them in nix-secrets, then run just update-nix-secrets for this host and its backup servers"

# NOTE: Run before enabling secureBoot on HOST. Keeps existing keys and only
# refreshes the backup in sops/HOST.yaml (keys/secureboot). See docs/secure-boot.md

# Create HOST's Secure Boot keys and back them up to sops
[group("admin")]
secure-boot-keys HOST:
    #!/usr/bin/env bash
    set -euo pipefail
    source {{ HELPERS_PATH }}
    secrets=${NIX_SECRETS_DIR:-../nix-secrets}
    if [ -z "${SOPS_AGE_KEY_CMD:-}" ] && command -v sops-age-identity >/dev/null; then
        SOPS_AGE_KEY_CMD=$(command -v sops-age-identity)
        export SOPS_AGE_KEY_CMD
    fi
    if ssh {{ HOST }} sudo test -d /var/lib/sbctl/keys; then
        green "{{ HOST }} already has Secure Boot keys, keeping them"
    elif yes_or_no "Create Secure Boot keys on {{ HOST }}?"; then
        ssh {{ HOST }} 'sudo nix shell nixpkgs#sbctl -c sbctl create-keys'
    else
        exit 1
    fi
    # On impermanent hosts /var/lib/sbctl only persists once secureBoot is
    # enabled, so also put the keys where that bind mount will come from
    ssh {{ HOST }} 'if [ -d /persist ] && ! mountpoint -q /var/lib/sbctl; then
        sudo install -d -m 0700 /persist/var/lib/sbctl &&
        sudo cp -a /var/lib/sbctl/. /persist/var/lib/sbctl/
    fi'
    owner_keys_here=0
    ssh {{ HOST }} sudo test -e /var/lib/sbctl/keys/PK/PK.key && owner_keys_here=1
    if [ "$owner_keys_here" = 0 ]; then
        yellow "{{ HOST }} has no PK/KEK private keys, so the sops backup (which has them) is left as it is"
    elif yes_or_no "Back up {{ HOST }}'s Secure Boot keys to sops/{{ HOST }}.yaml?"; then
        ssh {{ HOST }} 'sudo tar -C /var/lib/sbctl -czf - . | base64 -w0' |
            jq -Rs . |
            (cd "$secrets" && sops set --value-stdin "sops/{{ HOST }}.yaml" '["keys"]["secureboot"]')
        git -C "$secrets" add "sops/{{ HOST }}.yaml"
        green "Commit nix-secrets. Restore with: sops -d --extract '[\"keys\"][\"secureboot\"]' sops/{{ HOST }}.yaml | base64 -d | tar -tz"
    fi
    # Only the db key is needed to sign rebuilds. PK and KEK change what the
    # firmware trusts, so they stay in sops and secure-boot-enroll brings them
    # back while it runs
    if [ "$owner_keys_here" = 1 ] &&
        yes_or_no "Remove the PK and KEK private keys from {{ HOST }} (kept in sops)?"; then
        for k in PK/PK.key KEK/KEK.key; do
            backed_up=$(cd "$secrets" &&
                sops -d --extract '["keys"]["secureboot"]' "sops/{{ HOST }}.yaml" |
                base64 -d | tar -xzO "./keys/$k" | sha256sum)
            on_host=$(ssh {{ HOST }} sudo cat "/var/lib/sbctl/keys/$k" | sha256sum)
            if [ "$backed_up" != "$on_host" ]; then
                red "sops/{{ HOST }}.yaml doesn't hold the same keys/$k as {{ HOST }}, keeping it. Back up again first"
                exit 1
            fi
        done
        ssh {{ HOST }} 'for d in /var/lib/sbctl /persist/var/lib/sbctl; do
            sudo rm -f "$d/keys/PK/PK.key" "$d/keys/KEK/KEK.key"
        done'
        green "Removed. Restore them from sops with: just secure-boot-enroll {{ HOST }}"
    fi

# NOTE: The firmware must be in Secure Boot setup mode. Without MICROSOFT=1,
# sbctl refuses if the TPM event log shows option ROMs that need Microsoft's keys

# Enroll HOST's Secure Boot keys in its firmware
[group("admin")]
secure-boot-enroll HOST MICROSOFT="0":
    #!/usr/bin/env bash
    set -euo pipefail
    source {{ HELPERS_PATH }}
    secrets=${NIX_SECRETS_DIR:-../nix-secrets}
    if [ -z "${SOPS_AGE_KEY_CMD:-}" ] && command -v sops-age-identity >/dev/null; then
        SOPS_AGE_KEY_CMD=$(command -v sops-age-identity)
        export SOPS_AGE_KEY_CMD
    fi
    ssh -t {{ HOST }} 'sudo sbctl status && sudo sbctl verify'
    if ! ssh {{ HOST }} sudo test -e /var/lib/sbctl/keys/PK/PK.key; then
        green "Putting the PK and KEK private keys back on {{ HOST }} from sops while enrolling"
        (cd "$secrets" && sops -d --extract '["keys"]["secureboot"]' "sops/{{ HOST }}.yaml") |
            base64 -d |
            ssh {{ HOST }} sudo tar -xz -C /var/lib/sbctl ./keys/PK/PK.key ./keys/KEK/KEK.key
        trap 'ssh {{ HOST }} sudo rm -f /var/lib/sbctl/keys/PK/PK.key /var/lib/sbctl/keys/KEK/KEK.key' EXIT
    fi
    flags=""
    [ "{{ MICROSOFT }}" = 1 ] && flags="--microsoft"
    ssh -t {{ HOST }} "sudo sbctl enroll-keys $flags"
    echo "Now reboot {{ HOST }}, turn on Secure Boot in its firmware, then check: bootctl status"

# NOTE: Run once the host's full config is running. Asks before each step, so
# it can be re-run. See docs/tpm-ssh-keys.md

# Enroll a host's TPM keys: pubkeys, signing key, sops recipient, rebuilds
[group("admin")]
tpm-enroll HOST:
    scripts/tpm-enroll.sh {{ HOST }}

# Run by bootstrap-nixos after the first full rebuild
[group("admin")]
post-bootstrap HOST: (tpm-enroll HOST)

# NOTE: Each host may only run borg serve on its own repo; lines outside the
# marked block are kept. See scripts/oath-keys.sh

# Write TPM backup keys from nix-secrets to oath's authorized_keys (--dry-run to preview)
[group("admin")]
oath-keys *ARGS:
    SECRETS_DIR=../nix-secrets scripts/oath-keys.sh {{ ARGS }}

# NOTE: forces toplevel.drvPath, so every module and generated file is evaluated
# but nothing is built. Hosts without their own lock (iso) use the local one.
# Extra nix flags (eg: --override-input in CI) can be passed via $EVAL_ARGS.
# Evaluate a host (and its Minimal variant) without building it
[group("checks")]
eval HOST=`hostname`: (guard-private-host HOST)
    #!/usr/bin/env bash
    set -euo pipefail
    lock=locks/{{ HOST }}.lock
    [ -f "$lock" ] || lock=locks/$(hostname).lock
    for attr in {{ HOST }} {{ HOST }}Minimal; do
        [ "$attr" = isoMinimal ] && continue
        printf '%-14s ' "$attr"
        NIXPKGS_ALLOW_UNFREE=1 REPO_PATH=$(pwd) nix eval --raw \
            --impure \
            --no-write-lock-file \
            --reference-lock-file "$lock" \
            ${EVAL_ARGS-} \
            ".#nixosConfigurations.${attr}.config.system.build.toplevel.drvPath"
        echo
    done

# Evaluate every host against its own lock and summarize failures
[group("checks")]
eval-all:
    #!/usr/bin/env bash
    set -uo pipefail
    failed=()
    for dir in hosts/*/; do
        host=$(basename "$dir")
        [ "$host" = common ] && continue
        [[ " {{ private_hosts }} " == *" $host "* ]] && continue
        just eval "$host" || failed+=("$host")
    done
    if [ ${#failed[@]} -gt 0 ]; then
        echo "Evaluation failed for: ${failed[*]}" >&2
        exit 1
    fi
    echo "All hosts evaluate"

# Refresh dev environment with updated inputs
[group("dev")]
dev:
    @just rebuild-pre
    direnv reload

[group("dev")]
fmt:
    nix fmt --reference-lock-file locks/$(hostname).lock

#
# ========== Noctalia recipes ==========
#

# Generate json diff of current noctalia settings
[group("noctalia")]
noctalia-diff:
    @-json-diff <(jq -S . ~/.config/noctalia/settings.json) <(noctalia-shell ipc call state all | jq -S .settings)

# Dump noctalia settings
[group("noctalia")]
noctalia-json:
    noctalia-shell ipc call state all | jq -S .settings

# Dump noctalia settings as nix
[group("noctalia")]
noctalia-nix:
    @just noctalia-json | json2nix

# Save current noctalia settings to nix file
[group("noctalia")]
noctalia-save:
    #!/usr/bin/env bash
    SETTINGS=modules/home/desktop/noctalia/settings.nix
    echo "{ $(just noctalia-json | json2nix)}" > "$SETTINGS"

# Save current noctalia settings to host-specific settings file
[group("noctalia")]
noctalia-save-host:
    #!/usr/bin/env bash
    SETTINGS=hosts/$(hostname)/noctalia/settings.nix
    mkdir -p "$(dirname "$SETTINGS")"
    echo "{ $(just noctalia-json | json2nix)}" > "$SETTINGS"

# Backup the current noctalia json settings to backup folder
[group("noctalia")]
noctalia-backup:
    #!/usr/bin/env bash
    # A noctalia update can cause an IPC incompatibility that requires restart, but restart wipes
    # recent settings changes that may have happened and have not yet been caught by noctalia-snapshot-settings
    # service. A precautionary measure, since it's happened at least once before.
    # NOTE: If something is broken in the build, this might fail on rebuilds, but not pressing, so just ignore
    # FIXME: This doesn't work with v5
    # noctalia ipc call state all | jq -S .settings > ~/.cache/noctalia/backup/settings_pre_rebuild.json 2>/dev/null || true

# Diff current settings against the last rebuild backup
[group("noctalia")]
noctalia-diff-last-backup:
    @-json-diff <(jq -S . ~/.cache/noctalia/backup/settings_pre_rebuild.json) <(noctalia-shell ipc call state all | jq -S .settings)
