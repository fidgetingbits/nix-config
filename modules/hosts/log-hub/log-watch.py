"""Notify about connections, lookups and flows that haven't been seen before.

Reads what arrived in VictoriaLogs since the last run and reduces each entry to a key,
such as "ooze: backup.service (borg) -> tcp/22 public". A new key is pushed to ntfy
once. Keys from a source that is still in its learning period are only recorded.
"""

import ipaddress
import json
import os
import re
import sys
import time
import urllib.parse
import urllib.request

# Entries take a moment to become searchable
LAG = 30
# Read this far back again, for hosts that were slow to upload. Known keys are skipped.
OVERLAP = 3600
MAX_LINES = 20

CONNECTION = re.compile(
    r"new-connection proto=(\w+) dst=(\S+) port=(\d+) uid=(\d+) unit=([^/]*)/(\S*) comm=(.*)",
    re.DOTALL,
)
# Unbound's log-queries: "[pid:thread] info: 192.0.2.1 example.com. A IN"
LOOKUP = re.compile(r"info: ([0-9a-f.:]+) (\S+) ([A-Z0-9]+) IN\b")


def query(config, logsql, start, end):
    data = urllib.parse.urlencode(
        {"query": logsql, "start": start, "end": end}
    ).encode()
    with urllib.request.urlopen(
        config["logsUrl"] + "/select/logsql/query", data, timeout=120
    ) as response:
        for line in response:
            if line.strip():
                yield json.loads(line)


def parse_address(text):
    address = ipaddress.ip_address(text)
    return getattr(address, "ipv4_mapped", None) or address


def port_group(port):
    # Replies to clients and peer-to-peer traffic use a different high port each time
    return "high" if port >= 32768 else str(port)


def stable_name(name):
    """Drop the parts of a unit name that change on every run."""
    name = re.sub(r"[0-9a-f]{12,}", "*", name)
    return re.sub(r"\d+", "*", name)


def connection_key(entry):
    match = CONNECTION.match(entry.get("_msg", ""))
    if not match:
        return None
    proto, dst, port, uid, unit, sub, comm = match.groups()
    address = parse_address(dst)
    if address.is_loopback:
        return None
    # A slice only says which group the unit is in
    unit = sub if unit.endswith(".slice") and sub else unit
    where = "public" if address.is_global else str(address)
    host = entry.get("_HOSTNAME", "?")
    comm = stable_name("".join(c for c in comm if c.isprintable()))
    what = f"{proto}/{port_group(int(port))}" if proto in ("tcp", "udp") else proto
    who = f"{stable_name(unit) or 'kernel'} ({comm}, uid {uid})"
    return (
        host,
        f"{who} -> {what} {where}",
        f"e.g. {address}" if address.is_global else "",
    )


def load_suffixes(path):
    with open(path, encoding="utf-8") as file:
        return {
            line.split()[0]
            if line.isascii()
            else line.split()[0].encode("idna").decode()
            for line in file
            if line.strip() and not line.startswith("//")
        }


def registered_domain(name, suffixes):
    """example.co.uk for a.b.example.co.uk, per publicsuffix.org's rules."""
    labels = name.rstrip(".").lower().split(".")
    for i in range(len(labels)):
        rest = ".".join(labels[i:])
        if "!" + rest in suffixes:
            return rest
        if rest in suffixes or ".".join(["*", *labels[i + 1 :]]) in suffixes:
            return ".".join(labels[max(i - 1, 0) :])
    return ".".join(labels[-2:])


def lookup_key(entry, clients, suffixes):
    match = LOOKUP.search(entry.get("_msg", ""))
    if not match or match[1] not in clients:
        return None
    name = match[2]
    if name.endswith((".in-addr.arpa.", ".ip6.arpa.")):
        return None
    return (
        clients[match[1]],
        f"looks up {registered_domain(name, suffixes)}",
        f"e.g. {name}",
    )


def flow_key(entry, clients):
    # https://docs.netgate.com/pfsense/en/latest/monitoring/logs/raw-filter-format.html
    fields = entry.get("_msg", "").split(",")
    if len(fields) < 20 or fields[7] != "in":
        return None
    if fields[8] == "4":
        proto, src, dst, rest = fields[16], fields[18], fields[19], fields[20:]
    else:
        proto, src, dst, rest = fields[12], fields[15], fields[16], fields[17:]
    if src not in clients:
        return None
    proto = proto.lower()
    what = f"{proto}/{port_group(int(rest[1]))}" if proto in ("tcp", "udp") else proto
    action = "" if fields[6] == "pass" else f" ({fields[6]}ed)"
    return clients[src], f"gateway: {what} {dst}{action}", ""


def notify(config, title, lines):
    if len(lines) > MAX_LINES:
        lines = [*lines[:MAX_LINES], f"and {len(lines) - MAX_LINES} more"]
    request = urllib.request.Request(
        config["ntfyUrl"], "\n".join(lines).encode()[:4000], {"Title": title}
    )
    urllib.request.urlopen(request, timeout=30).close()


def main():
    with open(sys.argv[1], encoding="utf-8") as file:
        config = json.load(file)
    clients = config["clients"]
    suffixes = load_suffixes(config["publicSuffixList"])
    state_path = os.path.join(os.environ["STATE_DIRECTORY"], "state.json")
    now = int(time.time()) - LAG
    try:
        with open(state_path, encoding="utf-8") as file:
            state = json.load(file)
    except FileNotFoundError:
        state = {
            "until": now - 300,
            "learnUntil": {},
            "known": {},
            "lastSeen": {},
            "silent": [],
        }

    # _SYSTEMD_UNIT is set by journald, so another unit can't write these entries
    sources = {
        "connections": (
            '_SYSTEMD_UNIT:="connection-log.service"',
            connection_key,
        ),
        "lookups": (
            'app_name:="unbound" "info:"',
            lambda entry: lookup_key(entry, clients, suffixes),
        ),
        "flows": (
            'app_name:="filterlog"',
            lambda entry: flow_key(entry, clients),
        ),
    }

    new = {}
    for source, (logsql, to_key) in sources.items():
        for entry in query(config, logsql, state["until"] - OVERLAP, now):
            try:
                result = to_key(entry)
            except (ValueError, IndexError):
                print(
                    f"Can't parse {source} entry: {entry.get('_msg')!r}",
                    file=sys.stderr,
                )
                continue
            if result is None:
                continue
            host, key, example = result
            known = state["known"].setdefault(f"{source}/{host}", {})
            if key in known:
                continue
            known[key] = now
            learn_until = state["learnUntil"].setdefault(
                f"{source}/{host}", now + config["learnDays"] * 86400
            )
            if now >= learn_until:
                new.setdefault(host, []).append(f"{key} {example}".rstrip())

    # Journal entries carry _HOSTNAME, and the gateway's syslog carries hostname
    counts = "* | stats by (_HOSTNAME, hostname) max(_time) last"
    for entry in query(config, counts, state["until"], now):
        host = entry.get("_HOSTNAME") or entry.get("hostname")
        if host:
            state["lastSeen"][host] = now
    silent = [
        host
        for host, seen in state["lastSeen"].items()
        if now - seen > config["silentMinutes"] * 60
    ]
    newly_silent = [host for host in silent if host not in state["silent"]]

    # Saved last, so that a failed push is retried on the next run
    for host, lines in new.items():
        notify(config, f"{host}: new traffic", lines)
    if newly_silent:
        notify(config, "No logs received", newly_silent)

    state["until"] = now
    state["silent"] = silent
    with open(state_path + ".tmp", "w", encoding="utf-8") as file:
        json.dump(state, file)
    os.replace(state_path + ".tmp", state_path)


if __name__ == "__main__":
    main()
