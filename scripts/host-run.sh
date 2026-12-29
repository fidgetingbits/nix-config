#!/usr/bin/env bash
# Sourced by recipes that act on a host. Runs commands over ssh, or directly
# when the host is this machine, so hosts without sshd work too.
#
# target_host HOST   sets $host; asks before using this machine if HOST is ""
# host_run [-t] CMD  runs CMD (one shell string, like ssh) on $host
# host_cp SRC DEST   copies SRC on $host to DEST here

function target_host() {
    host=${1:-}
    if [ -z "$host" ]; then
        host=$(hostname)
        yes_or_no "No host given. Use this machine ($host)?" || exit 1
    fi
}

function is_local() {
    [ "$host" = "$(hostname)" ]
}

function host_run() {
    local tty=()
    if [ "${1:-}" = -t ]; then
        tty=(-t)
        shift
    fi
    if is_local; then
        bash -c "$*"
    else
        # shellcheck disable=SC2029 # one command string, as ssh takes it
        ssh "${tty[@]}" "$host" "$*"
    fi
}

function host_cp() {
    if is_local; then
        cp "$1" "$2"
    else
        scp "$host:$1" "$2"
    fi
}
