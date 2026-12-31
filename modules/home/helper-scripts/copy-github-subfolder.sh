#!/usr/bin/env bash
set -euo pipefail

if [ $# -ne 1 ] || [[ ! $1 =~ ^(https://github\.com/[^/]+/[^/]+)/(tree|blob)/([^/]+)/(.+)$ ]]; then
    echo "Usage: $(basename "$0") https://github.com/<owner>/<repo>/tree/<branch or commit>/<folder>"
    exit 1
fi
repo="${BASH_REMATCH[1]}"
ref="${BASH_REMATCH[3]}"
folder="${BASH_REMATCH[4]%/}"
dest=$(basename "$folder")

if [ -e "$dest" ]; then
    echo "ERROR: $dest already exists here"
    exit 1
fi

tmp_dir=$(mktemp -d)
trap 'rm -rf "$tmp_dir"' EXIT

# Only download the files of the folder we want
git clone --quiet --depth 1 --filter=blob:none --no-checkout "$repo" "$tmp_dir"
git -C "$tmp_dir" fetch --quiet --depth 1 --filter=blob:none origin "$ref"
git -C "$tmp_dir" sparse-checkout set --no-cone "/$folder"
git -C "$tmp_dir" checkout --quiet FETCH_HEAD
cp -R "$tmp_dir/$folder" "$dest"
echo "Copied $folder to $dest"
