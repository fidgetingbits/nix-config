#!/usr/bin/env bash
# Write the TPM backup keys from nix-secrets into a marked block of the borg
# user's authorized_keys on oath (the Synology, which nix-config doesn't manage).
#
# Each host's keys/<host>/tpm/backup.pub becomes one entry. Lines outside the
# block (admin logins, keys added by hand) are left alone, and the old file is
# copied to authorized_keys.bak.<time> first.
#
# By default an entry may only run `borg serve` on that host's own repo. Hosts
# in OATH_ALL_REPOS may serve any repo under OATH_REPOS (admin). Hosts in
# OATH_FULL_ACCESS get a plain entry: ooze drives mirror-oath-backups, which
# runs a script on oath and forwards its agent.
#
# usage: scripts/oath-keys.sh [--dry-run]
# env:   SECRETS_DIR (../nix-secrets), OATH_SSH (oath), OATH_USER (borg),
#        OATH_REPOS (/volume1/backups), OATH_BORG (/usr/local/bin/borg),
#        OATH_SKIP ("moth myth": they back up to each other, not oath),
#        OATH_ALL_REPOS ("ossa"), OATH_FULL_ACCESS ("ooze")
set -euo pipefail

secrets=${SECRETS_DIR:-../nix-secrets}
target=${OATH_SSH:-oath}
user=${OATH_USER:-borg}
repos=${OATH_REPOS:-/volume1/backups}
borg=${OATH_BORG:-/usr/local/bin/borg}
skip=" ${OATH_SKIP-moth myth} "
all=" ${OATH_ALL_REPOS-ossa} "
full=" ${OATH_FULL_ACCESS-ooze} "
dry_run=0
[ "${1:-}" = "--dry-run" ] && dry_run=1

begin="# BEGIN nix-config TPM backup keys (scripts/oath-keys.sh)"
end="# END nix-config TPM backup keys"

block="$begin"$'\n'
count=0
for pub in "$secrets"/keys/*/tpm/backup.pub; do
    [ -e "$pub" ] || continue
    host=$(basename "$(dirname "$(dirname "$pub")")")
    case "$skip" in *" $host "*) continue ;; esac
    key=$(tr -d '\n' <"$pub")
    case "$full" in
    *" $host "*) block+="$key"$'\n' ;;
    *)
        case "$all" in
        *" $host "*) restrict="--restrict-to-path $repos" ;;
        *) restrict="--restrict-to-repository $repos/$host" ;;
        esac
        block+="restrict,command=\"$borg serve $restrict\" $key"$'\n'
        ;;
    esac
    count=$((count + 1))
done
block+="$end"

echo "$block"
if [ "$dry_run" = 1 ]; then
    echo "(dry run, $count keys, nothing written)"
    exit 0
fi

# Runs on oath as root. Replaces the block (or appends it) and keeps the
# file's owner and mode.
remote=$(
    cat <<EOF
set -eu
home=\$(awk -F: -v u=$user '\$1==u{print \$6}' /etc/passwd)
[ -n "\$home" ] || { echo "no user $user on oath" >&2; exit 1; }
f="\$home/.ssh/authorized_keys"
mkdir -p "\$home/.ssh"
touch "\$f"
cp -p "\$f" "\$f.bak.\$(date +%Y%m%d%H%M%S)"
tmp=\$(mktemp "\$f.new.XXXXXX")
awk -v b='$begin' -v e='$end' '\$0==b{skip=1;next} \$0==e{skip=0;next} !skip' "\$f" >"\$tmp"
cat >>"\$tmp" <<'KEYS'
$block
KEYS
chown $user "\$tmp"
chmod 600 "\$tmp"
mv "\$tmp" "\$f"
echo "Wrote $count keys to \$f"
EOF
)
# -t so sudo on the Synology can ask for a password. RemoteCommand=none
# overrides the login shell set for oath in ~/.ssh/config.
ssh -t -o RemoteCommand=none "$target" "echo $(printf '%s' "$remote" | base64 -w0) | base64 -d | sudo bash"
