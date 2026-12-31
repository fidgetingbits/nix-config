#! /usr/bin/env bash
set -euo pipefail

if [ -d .git-crypt ]; then
    # Without --no-renames, a renamed file could go unchecked
    mapfile -d '' -t STAGED_FILES < <(git diff --cached --name-only --no-renames --diff-filter=d -z)
    if [ "${#STAGED_FILES[@]}" -gt 0 ]; then
        if ! git-crypt status "${STAGED_FILES[@]}" &>/dev/null; then
            git-crypt status -e "${STAGED_FILES[@]}"
            echo 'Error: Unencrypted files found that should be encrypted'
            echo 'Please:'
            echo "1. git restore --staged ${STAGED_FILES[*]}"
            echo "2. git-crypt unlock (if not already unlocked)"
            echo "3. git add ${STAGED_FILES[*]}"
            exit 1
        fi
    fi
fi
