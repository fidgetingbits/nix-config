# shellcheck disable=SC2148
# NOTE: See ./default.nix:19 for packaging
#
# Overview:
#   enter the synology as borg user, forwarding an agent that holds the borg key
#   have the synology rsync each sub folder to moth, authenticating through the
#   forwarded agent. The synology isn't on the VPN, so the same ssh connection
#   gives it a local port that leads to moth over our VPN link
#   with --compact, first run borg compact on every repo on the synology
#
# FIXME: Rework to deduplicate as much as possible with long-rsync/mirror-backups

# set -x

STARTED=$(date "+%Y-%m-%d %H:%M:%S")
# KEY_FILE and KEY_AGENT come from the nix package. With no KEY_AGENT,
# KEY_FILE is a private key and is loaded into a short-lived agent.
KEY_FILE=${KEY_FILE:-/root/.ssh/id_borg}
KEY_AGENT=${KEY_AGENT:-}
SOURCE_HOST=oath
SOURCE_FOLDER="/volume1/backups/"
SOURCE_USER=borg
BORG_PATH=${BORG_PATH:-/usr/local/bin/borg}

SOURCE="$SOURCE_USER@$SOURCE_HOST"

DEST_USER=borg
DEST_HOST=moth
DEST_ADDRESS=${DEST_ADDRESS:-$DEST_HOST} # VPN address, from the nix package
DEST_FOLDER="/mnt/storage/mirror/aa/"

# Give up after this many failures in a row
MAX_FAILURES=20
RETRY_DELAY=${RETRY_DELAY:-60}

COMPACT=""
case "${1:-}" in
"") ;;
--compact) COMPACT=1 ;;
*)
    echo "Usage: $(basename "$0") [--compact]"
    exit 1
    ;;
esac

# Reduce the noise of warnings, don't prompt for yubikey when key has been planted, etc
# FIXME: We should be able to remove some of these as they were more relevant
# to long-rsync where we don't know if we already have the keys
declare -a sshArgs=(
    "-o" "PreferredAuthentications=publickey"
    "-o" "VisualHostKey=no"
    "-o" "LogLevel=ERROR"
    "-o" "StrictHostKeyChecking=no"
    # known_hosts is a bind mounted file with impermanence, so ssh can't replace it
    "-o" "UpdateHostKeys=no"
    "-o" "port=${SSH_PORT:-22}")

function runSshI {
    # shellcheck disable=SC2029
    ssh "${sshArgs[@]}" -o IdentitiesOnly=yes -o IdentityAgent="$KEY_AGENT" -i "$KEY_FILE" "$@"
}

function runScp {
    scp -O "${sshArgs[@]}" -o IdentitiesOnly=yes -o IdentityAgent="$KEY_AGENT" -i "$KEY_FILE" "$@"
}

# Free the space of pruned archives in the repos on the synology. Hosts prune
# after each backup but never compact. Doesn't need the repo passphrases.
function compactRepos {
    # Compacting a repo can be silent for hours, so keep the connection alive
    runSshI -o ServerAliveInterval=60 "$SOURCE" "sh -s" <<EOF
status=0
df -h "$SOURCE_FOLDER"
for config in "${SOURCE_FOLDER%/}"/*/config; do
    repo=\$(dirname "\$config")
    [ -d "\$repo/data" ] || continue
    echo "Compacting \$repo"
    # The lock wait covers a host that is still backing up. stdin is this script
    if ! nice -n 19 "$BORG_PATH" compact --verbose --lock-wait 3600 "\$repo" </dev/null 2>&1; then
        echo "FAILED: \$repo"
        status=1
    fi
done
df -h "$SOURCE_FOLDER"
exit \$status
EOF
}

# Listen on a port on the synology that leads to moth's ssh, while running a command
function runWithTunnel {
    local port=$1
    shift
    runSshI \
        -o ExitOnForwardFailure=yes \
        -o ServerAliveInterval=60 \
        -R "127.0.0.1:$port:$DEST_ADDRESS:${SSH_PORT:-22}" \
        "$@"
}

# A new port each time, since the old one can stay busy after a lost connection
function randomPort {
    shuf -i 40000-60000 -n 1
}

started_agent=""
function cleanup {
    runSshI "$SOURCE" "rm -f rsync.sh"
    rm -rf "$tmp_dir"
    if [ -n "$started_agent" ]; then
        SSH_AGENT_PID="$started_agent" ssh-agent -k >/dev/null
    fi
}

TOOL=$(basename "$0")
LOCK=$(basename "${0%.*}")

if [ $UID != 0 ]; then
    echo "ERROR: Script needs to access root-stored borg identity"
    exit 1
fi

# Don't allow this script to be run at the same time
exec {LOCKFD}>/var/lock/"$LOCK".lock
if [ -n "$COMPACT" ]; then
    # Only runs monthly, so wait for a running mirror instead of skipping
    flock "$LOCKFD"
elif ! flock -n "$LOCKFD"; then
    echo "Another copy of $TOOL is running; exiting"
    exit 0
fi

tmp_dir=$(mktemp -d)
trap cleanup EXIT
if [ -z "$KEY_AGENT" ]; then
    eval "$(ssh-agent -s -a "$tmp_dir/agent.sock")" >/dev/null
    started_agent="$SSH_AGENT_PID"
    ssh-add -q "$KEY_FILE"
    ssh-keygen -y -f "$KEY_FILE" >"$tmp_dir/key.pub"
    KEY_AGENT="$tmp_dir/agent.sock"
    KEY_FILE="$tmp_dir/key.pub"
fi

# Compact and mirror in one run, so we never mirror a repo mid-compact. A failed
# compact leaves the repo usable, so mirror either way.
compact_log="$tmp_dir/compact.log"
compact_result=""
if [ -n "$COMPACT" ]; then
    compact_result=", compact ok"
    if ! compactRepos | tee "$compact_log"; then
        compact_result=", compact FAILED"
    fi
fi

# /bin/rsync is what's on the synology, but allow override
RSYNC_PATH="/run/current-system/sw/bin/rsync"
FILENAME="rsync.sh"
cat >>"$tmp_dir"/rsync.sh <<EOF
set -x
exec {LOCKFD}>~/"$LOCK".lock
if ! flock -n \$LOCKFD; then
    echo "Another copy of $TOOL is running; exiting"
    exit 1
fi

# DEST_PORT is our end of the tunnel to moth. ssh uses the first port it's given
DEST_SSH="ssh -o port=\$DEST_PORT -o HostKeyAlias=$DEST_HOST ${sshArgs[*]} -o BatchMode=yes"

# This syncs to a destination folder that may already have contents mirrored/synced
# from other servers. This means in order to use --delete, we must iterate over each
# sub directory

found=0
status=0
for sub in \$(find "$SOURCE_FOLDER" -mindepth 1 -maxdepth 1 -type d -printf "%P\n"); do
    echo "Processing collection subfolder: \$sub"
    found=1

    # e.g., /mnt/storage/mirror/aa/ossa
    DEST_SUBFOLDER="${DEST_FOLDER%/}/\$sub"

    # Create the folder if it doesn't exist already
    \$DEST_SSH "$DEST_USER@127.0.0.1" \
        "mkdir -p \$DEST_SUBFOLDER 2>/dev/null || true"

    # FIXME: Fix this messing up the permissions of the destination folder (becomes 711)
    # We will want to add --delete eventually
    #
    # Debug:
    # --remote-option=--log-file=/tmp/rlog
    # --dry-run
    echo "Mirroring \$sub"
    rsync -aHSP \
        --stats \
        --rsync-path=$RSYNC_PATH \
        --delete \
        --chmod=Dg+srwx,Fg+rw,o-rwx \
        -e "\$DEST_SSH" \
        "$SOURCE_FOLDER/\$sub/" \
        "$DEST_USER@127.0.0.1:\$DEST_SUBFOLDER" || {
        # 24 is only that a host cleaned up its repo in the meantime
        [ \$? = 24 ] || {
            echo "FAILED: \$sub"
            status=1
        }
    }
    # This script is read from stdin, so don't let ssh take the rest of it
done </dev/null
[ \$found = 1 ] || { echo "FAILED: nothing in $SOURCE_FOLDER"; exit 1; }
exit \$status
EOF

runScp "$tmp_dir/$FILENAME" "$SOURCE:$FILENAME"

# Retrying doesn't help if the synology refuses the tunnel, so check that first
if ! runWithTunnel "$(randomPort)" "$SOURCE" true; then
    echo "ERROR: $SOURCE_HOST refused the tunnel, check AllowTcpForwarding in its sshd_config"
    msmtp -t <<EOF
To: ${RECIPIENTS:-}
From: ${DELIVERER:-}
Subject: [$(hostname): mirror]: Mirroring backups from $SOURCE_HOST to $DEST_HOST FAILED$compact_result

$SOURCE_HOST refused the ssh tunnel to $DEST_HOST. Check AllowTcpForwarding in its sshd_config.

$(cat "$compact_log" 2>/dev/null || true)
EOF
    exit 1
fi

# Run the rsync command on the source host in a loop until it completes. A long copy can
# lose its connection many times, so that only counts as a failure if it happens quickly.
# ForwardAgent lets the synology's ssh to moth sign with our key, without the
# key itself leaving this host
mirror_log="$tmp_dir/mirror.log"
failures=0
attempt_started=$SECONDS
until port=$(randomPort) &&
    runWithTunnel "$port" -o ForwardAgent=yes "$SOURCE" "DEST_PORT=$port sh < $FILENAME" 2>&1 | tee "$mirror_log"; do
    # 255 is ssh itself, anything else comes from the script on the synology
    if [ $? = 255 ] && [ $((SECONDS - attempt_started)) -gt 600 ]; then
        failures=0
    else
        failures=$((failures + 1))
    fi
    if [ "$failures" -ge "$MAX_FAILURES" ]; then
        echo "ERROR: Giving up, mirroring failed $failures times in a row"
        msmtp -t <<EOF
To: ${RECIPIENTS:-}
From: ${DELIVERER:-}
Subject: [$(hostname): mirror]: Mirroring backups from $SOURCE_HOST to $DEST_HOST FAILED$compact_result

Gave up after $failures failed attempts in a row. Started at $STARTED. The end of the last attempt:

$(tail -c 5000 "$mirror_log" | tr '\r' '\n')

$(cat "$compact_log" 2>/dev/null || true)
EOF
        exit 1
    fi
    echo "Mirroring failed or lost its connection, retrying..."
    sleep "$RETRY_DELAY" # Maybe to cool down disks if connection loss was related? Because of moth historical heat issues...
    attempt_started=$SECONDS
done

ENDED=$(date "+%Y-%m-%d %H:%M:%S")

# RECIPIENTS and DELIVERER come from nix package
msmtp -t <<EOF
To: ${RECIPIENTS:-}
From: ${DELIVERER:-}
Subject: [$(hostname): mirror]: Mirroring backups from $SOURCE_HOST to $DEST_HOST completed$compact_result

Copy from $SOURCE_HOST to $DEST_HOST completed

Ran from $STARTED until $ENDED

$(cat "$compact_log" 2>/dev/null || true)
EOF

echo "Copy from $SOURCE_HOST to $DEST_HOST completed"

# Show up as a failed unit as well
[[ $compact_result != *FAILED ]]
