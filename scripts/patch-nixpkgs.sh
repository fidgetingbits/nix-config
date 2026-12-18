#!/usr/bin/env bash
# See https://github.com/PerchunPak/ghcherry

set -u

HOST="${1?Missing host argument}"

nixpkgs_rev=$(
    nix flake metadata \
        --reference-lock-file locks/"$HOST".lock \
        --json |
        jq -er '.locks.nodes."nixpkgs-unstable-upstream".locked.rev'
)

mapfile -t prs < <(jq -r '.[] | "NixOS/nixpkgs#\(.number)"' "$(dirname -- "${BASH_SOURCE[0]}")"/tracked-prs.json)

if [ ${#prs[@]} -eq 0 ]; then
    echo "No tracked PRs to cherry pick"
else
    GITHUB_TOKEN=$(cat ~/.config/sops-nix/secrets/tokens/ghcherry) \
        nix run github:NixOS/nixpkgs/nixpkgs-unstable#ghcherry -- \
        --target fidgetingbits/nixpkgs@patched \
        --first-hard-reset-to "NixOS/nixpkgs/$nixpkgs_rev" \
        "${prs[@]}"

    nix flake update \
        --reference-lock-file locks/"$HOST".lock \
        --timeout 5 \
        --output-lock-file locks/"$HOST".lock \
        nixpkgs-unstable

    # `patched` is force-reset on every run, so commits that older host locks
    # point at stop being on any branch and GitHub may eventually drop them.
    # Pin each patched commit with an immutable tag so every lock stays fetchable.
    patched_rev=$(
        nix flake metadata \
            --reference-lock-file locks/"$HOST".lock \
            --json |
            jq -er '.locks.nodes."nixpkgs-unstable".locked.rev'
    )
    tag="patched-${nixpkgs_rev:0:12}-${patched_rev:0:12}"
    status=$(
        curl -sS -o /dev/null -w '%{http_code}' \
            -X POST \
            -H "Authorization: Bearer $(cat ~/.config/sops-nix/secrets/tokens/ghcherry)" \
            -H "Accept: application/vnd.github+json" \
            https://api.github.com/repos/fidgetingbits/nixpkgs/git/refs \
            -d "{\"ref\":\"refs/tags/$tag\",\"sha\":\"$patched_rev\"}"
    )
    case "$status" in
    201) echo "Tagged fidgetingbits/nixpkgs@$patched_rev as $tag" ;;
    422) echo "Tag $tag already exists" ;;
    *) echo "WARN: failed to tag fidgetingbits/nixpkgs@$patched_rev (HTTP $status)" >&2 ;;
    esac
fi
