# Shared recipes. Configs that use nix-config as a library import this file;
# it pulls in the other files in this folder
#
# INTRODUS_JUST comes from the dev shell and is the introdus in this machine's
# lock. Set it to a checkout's just folder (absolute path) to try out changes.
import x"${INTRODUS_JUST:-../../introdus/just}/base.just"
import 'secrets.just'
import 'tpm.just'
import 'boot.just'
import 'unlock.just'

private_hosts := ""

# nix-config's own files (scripts/), wherever the importing justfile lives
nix_config_dir := source_directory() + "/.."

# Imported recipes don't count as the first recipe, so mark it explicitly
[private]
[default]
default:
    @just --list

[private]
guard-private-host HOST:
    #!/usr/bin/env bash
    for h in {{ private_hosts }}; do
        if [ "{{ HOST }}" = "$h" ]; then
            echo "Error: '{{ HOST }}' is managed by a private wrapper flake. Run 'just' from that repo instead." >&2
            exit 1
        fi
    done

[private]
copy-lock-in HOST=`hostname`:
    @mkdir -p locks
    @cp locks/{{ HOST }}.lock flake.lock || (cp "locks/$(hostname).lock" locks/{{ HOST }}.lock && git add locks/{{ HOST }}.lock && cp locks/{{ HOST }}.lock flake.lock)
    @git add --intent-to-add -f flake.lock
    @git update-index --assume-unchanged flake.lock

[private]
copy-lock-out HOST=`hostname`:
    @mkdir -p locks
    @cp flake.lock locks/{{ HOST }}.lock 2>/dev/null && \
    (git rm --cached -f flake.lock > /dev/null || true) && \
    rm -f flake.lock || true

# Run post-build checks, like if sops is running properly afterwards
[private]
rebuild-post: check-sops

[group("checks")]
check HOST=`hostname` ARGS="": (guard-private-host HOST)
    #!/usr/bin/env bash
    BUILD_FOLDER=$(mktemp -d)
    echo "Prepping build folder: $BUILD_FOLDER"
    cp -R . "$BUILD_FOLDER"
    trap 'rm -rf "$BUILD_FOLDER"' EXIT
    cd "$BUILD_FOLDER" || exit 1

    NIXPKGS_ALLOW_UNFREE=1 REPO_PATH=$(pwd) nix flake check \
        --impure \
        --keep-going \
        --show-trace \
        --reference-lock-file locks/{{ HOST }}.lock \
        --output-lock-file locks/{{ HOST }}.lock \
        {{ ARGS }}

# Rebuild specified host
[group("building")]
rebuild HOST=`hostname` NO_SWITCH="0": && rebuild-post
    @just rebuild-host {{ HOST }} {{ NO_SWITCH }}

# Rebuild specified host, but don't auto-switch
[group("building")]
boot HOST=`hostname`:
    @just rebuild-host {{ HOST }} 1

# NOTE: Needed the first time a host gets new sops secrets that end up in the
# initrd, because switch installs the bootloader before activating
# Rebuild specified host, running nixos-rebuild test before switch
[group("building")]
test-first HOST=`hostname`: && rebuild-post
    @just rebuild-host {{ HOST }} 0 1

# Rebuild specified host and then run a flake check
[group("building")]
rebuild-full HOST=`hostname`: && rebuild-post
    @just rebuild-host {{ HOST }}
    just check {{ HOST }}

# Run nixos-rebuild on the remote host
[group("building")]
rebuild-host HOST=`hostname` NO_SWITCH="0" TEST_FIRST="0": (guard-private-host HOST)
    #!/usr/bin/env bash
    just rebuild-pre {{ HOST }}
    REPO_DIR=$(pwd)
    BUILD_FOLDER=$(mktemp -d)
    echo "Prepping build folder: $BUILD_FOLDER"
    cp -R . "$BUILD_FOLDER"
    trap 'rm -rf "$BUILD_FOLDER"' EXIT
    cd "$BUILD_FOLDER" || exit 1
    just copy-lock-in {{ HOST }}
    args=()
    if [ "{{ NO_SWITCH }}" = "1" ]; then
        args+=(--no-switch)
    fi
    if [ "{{ TEST_FIRST }}" = "1" ]; then
        args+=(--test-first)
    fi
    rebuild-host "${args[@]}" {{ HOST }}
    rc=$?
    just copy-lock-out {{ HOST }}
    # Everything above ran in a throwaway copy that the trap deletes, so carry
    # the results we want to keep back to the real repo.
    if [ "$rc" -eq 0 ]; then
        # Keep any lock changes nix made during the build (e.g. a new input)
        if ! cmp -s "locks/{{ HOST }}.lock" "$REPO_DIR/locks/{{ HOST }}.lock"; then
            cp "locks/{{ HOST }}.lock" "$REPO_DIR/locks/{{ HOST }}.lock"
            echo "Updated locks/{{ HOST }}.lock with changes from the build"
        fi
        # rebuild-host tags buildable commits in the copy's .git; keep the tags
        git -C "$REPO_DIR" fetch --quiet "$BUILD_FOLDER" \
            'refs/tags/{{ HOST }}-buildable-*:refs/tags/{{ HOST }}-buildable-*' || true
    fi
    cd "$REPO_DIR" || exit 1
    exit "$rc"
