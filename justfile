set allow-duplicate-variables

import 'just/base.just'

private_hosts := "twig"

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
