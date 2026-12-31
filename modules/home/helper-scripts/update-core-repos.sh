#!/usr/bin/env bash
set -euo pipefail

function talon_folders() {
    find -L "$HOME/.talon/user/" -mindepth 1 -maxdepth 1 -type d -print0 | while IFS= read -r -d '' repo; do
        if [ -L "$repo" ]; then
            repo=$(readlink -f "$repo")
        fi
        echo "$repo"
    done
}

# Not all of these will exist on every system, but we deal with that later
repo_paths=(
    "$HOME/dev/nix/config/nix-config"
    "$HOME/dev/nix/config/neovim"
    "$HOME/dev/nix/config/nix-secrets"
)

while IFS= read -r line; do
    repo_paths+=("$line")
done < <(talon_folders)

failed=()
for i in "${repo_paths[@]}"; do
    if [ ! -d "$i" ]; then
        echo "Skipping $i, not a directory"
        continue
    fi
    cd "$i"
    echo "Updating $i"
    if ! git pull --rebase --autostash; then
        # Put the branch and any stashed changes back the way they were
        git rebase --abort 2>/dev/null || true
        failed+=("$i")
    fi
    cd - >/dev/null
done

if [ ${#failed[@]} -gt 0 ]; then
    echo "Couldn't update:"
    printf '  %s\n' "${failed[@]}"
    exit 1
fi
