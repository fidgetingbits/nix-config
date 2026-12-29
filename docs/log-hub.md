# Log hub

`logHub` collects logs in [VictoriaLogs](https://docs.victoriametrics.com/victorialogs/)
and sends a phone notification through ntfy when something shows up for the first time.

| Source | What it records | Sent by |
| --- | --- | --- |
| Connections | Which unit and program connected to which address and port | `connectionLog` on each NixOS host, in its journal |
| Lookups | Which LAN client looked up which name | Unbound on the gateway |
| Flows | Connections of hosts that can't run `connectionLog` | Gateway firewall rules with logging on |

The rest of each host's journal is stored too.

## Notifications

`log-watch` runs every 5 minutes. It reduces each entry to a short description and
notifies once per new description:

- **Connections:** unit, program, uid, protocol, port, and the address if it's a private
  one. All public addresses count as the same, because CDNs change theirs constantly.
  New public destinations show up as lookups instead.
- **Lookups:** client and registered domain (`example.co.uk`), for `watchedClients` only.
- **Flows:** client, protocol, port and address, for `watchedClients` only.
- **Silence:** a host that used to send logs hasn't for `silentMinutes`.

Each source and host has its own learning period, starting with its first entry. During
`learnDays` (14) everything is recorded as known and nothing is sent. To start learning
again, delete `/var/lib/log-watch/state.json` on the hub.

## Setting up the hub

1. Make a password hash with `nix run nixpkgs#ntfy-sh -- user hash`, and add it to
   `sops/<hub>.yaml` in nix-secrets. Do this before building:

   ```yaml
   ntfy:
     auth-users: "aa:$2a$10$...:admin"
   ```

2. Make `ntfy.<hub>.<domain>` resolve, the same way as the hub's other services.
3. Rebuild, then test the push from the hub:
   `curl -d test http://127.0.0.1:2586/hosts`
4. In the ntfy app, set the default server to `https://ntfy.<hub>.<domain>`, add the user
   under "Manage users", and subscribe to `hosts`.

## Setting up the gateway (pfSense)

1. **Status > System Logs > Settings**
   - Log Message Format: `syslog (RFC 5424, with RFC 3339 microsecond-precision timestamps)`
   - Enable Remote Logging: on
   - Source Address: the LAN interface
   - Remote log servers: `<hub's LAN IP>:5140`
   - Remote Syslog Contents: Firewall Events and DNS Events
2. **Services > DNS Resolver > General Settings > Custom options.** Add the line under
   the existing `server:` if there is one:

   ```
   server:
     log-queries: yes
   ```

3. **Firewall > Aliases**: make an alias with the hosts whose flows should be logged.
4. **Firewall > Rules > LAN**: add a pass rule with that alias as the source, any
   destination, and "Log packets that are handled by this rule" ticked. Put it right above
   the general allow rule, so that it doesn't come before any block rules.

## Adding a host

Set `connectionLog.enable` and `connectionLog.hubUrl`. VictoriaLogs only listens on the
hub's loopback address, so other hosts need a route to it first.

## Searching

`ssh -L 9428:127.0.0.1:9428 <hub>`, then open <http://localhost:9428/select/vmui>.

```
_SYSTEMD_UNIT:="connection-log.service" "unit=forgejo.service"
_SYSTEMD_UNIT:="connection-log.service" | extract "dst=<dst> port=<port> " | stats by (dst, port) count() n | sort by (n desc)
app_name:="unbound" "info: 192.0.2.10 "
```

On a host itself, `journalctl -u connection-log -f` shows its connections live.
