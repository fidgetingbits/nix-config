#!/usr/bin/env bash
# See https://github.com/PerchunPak/ghcherry

set -euo pipefail

HOST="${1?Missing host argument}"

nixpkgs_rev=$(
    nix flake metadata \
        --reference-lock-file locks/"$HOST".lock \
        --json |
        jq -er '.locks.nodes."nixpkgs-unstable-upstream".locked.rev'
)

mapfile -t prs < <(jq -r '.[] | "NixOS/nixpkgs#\(.number)"' "$(dirname -- "${BASH_SOURCE[0]}")"/tracked-prs.json)

GITHUB_TOKEN=$(cat ~/.config/sops-nix/secrets/tokens/ghcherry)

if [ ${#prs[@]} -eq 0 ]; then
    # ghcherry needs at least one PR, so move the branch ourselves. Otherwise it
    # stays on whatever nixpkgs the last tracked PR was applied to.
    echo "No tracked PRs, resetting patched to $nixpkgs_rev"
    curl --silent --show-error --fail-with-body --output /dev/null \
        --request PATCH \
        --header @- \
        --data "{\"sha\": \"$nixpkgs_rev\", \"force\": true}" \
        https://api.github.com/repos/fidgetingbits/nixpkgs/git/refs/heads/patched \
        <<<"Authorization: Bearer $GITHUB_TOKEN"
else
    GITHUB_TOKEN="$GITHUB_TOKEN" \
        nix run github:NixOS/nixpkgs/nixpkgs-unstable#ghcherry -- \
        --target fidgetingbits/nixpkgs@patched \
        --first-hard-reset-to "NixOS/nixpkgs/$nixpkgs_rev" \
        "${prs[@]}"
fi

nix flake update \
    --reference-lock-file locks/"$HOST".lock \
    --timeout 5 \
    --output-lock-file locks/"$HOST".lock \
    nixpkgs-unstable
