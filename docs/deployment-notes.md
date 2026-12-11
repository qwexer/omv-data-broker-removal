# Deployment notes (sanitized)

This is a sanitized record of a real OMV deployment. Personal identifiers, addresses, hostnames, IPs, tokens, and passwords have been replaced with placeholders.

## Environment (example)

| Fact | Example value |
|---|---|
| Host | OMV host on Debian (example: Debian 13 / OMV 8.x) |
| Runtime | Docker (Compose plugin) |
| Appdata share | `/srv/<disk-uuid>/appdata` (use OMV `${{ sf:"appdata" }}` substitution) |
| Container user | `appuser:users` (example `1001:100`) |
| LAN bind | `<LAN_IP>:8085` |
| Upstream tool | `gary23w/f-ck_data_brokers` pinned commit: `<record-commit-hash>` |

## What was deployed

- `fdb-pages` (`caddy:2-alpine`) serving `/srv` read-only on `<LAN_IP>:8085`.
- `fdb-person-a` and `fdb-person-b` (`python:3.12-slim`, `sleep infinity`) as exec targets.
- Per-person mounts:
  - `.../fdb/app` -> `/app` (ro)
  - `.../fdb/bin` -> `/opt/fdb` (ro)
  - `.../fdb/home/<person>` -> `/state`
  - `.../fdb/public/<person>` -> `/public`
- `bin/weekly.sh` runs `auto` (mode depends on env), writes status, copies only `send.html`/`forms.html` to `/public`, and posts an ntfy digest.

## Actual execution record (sanitized)

1. Created compose file in OMV Compose plugin and set env values:
   - `FDB_NTFY_TOPIC_PERSON_A=<random-hex>`
   - `FDB_NTFY_TOPIC_PERSON_B=<random-hex>`
2. Created the `appdata/fdb/` tree and copied the upstream checkout to `appdata/fdb/app` (pinned commit recorded). Placed `weekly.sh` in `appdata/fdb/bin/`.
3. Started the compose file in OMV (Up).
4. Verified:
   - all three containers up; tool containers idle; pages bound to LAN IP only.
   - `fuck_data_brokers` version printed inside container.
   - egress/CA OK (registry fetch to `https://cppa.ca.gov/data_broker_registry/registry.csv` returned 200).
   - `/<person>/state.json` and `/<person>/outbox/` returned 404 (not exposed).
5. Ran interactive `setup` per person (names/emails/region; `us_other` path for Ohio residents in the original deployment). Refreshed broker list (`brokers`) and confirmed `status`.
6. Generated a pilot batch (~26 name-matched people-search/profile companies) per person, published pages via `weekly.sh`, and (manual path) recorded `sent all` after sending from the person's own mailbox.
7. Created OMV Scheduled Tasks (weekly, `root`):
   - `docker exec fdb-person-a sh /opt/fdb/weekly.sh`
   - `docker exec fdb-person-b sh /opt/fdb/weekly.sh`

## Auto-send variant (per-person, opt-in)

For one person, auto-send + inbox reading was enabled (one person only in the original deployment):

- Added to compose environment (OMV env field, secret): `FDB_SMTP_PASS_PERSON_A=<gmail-app-password>`
- Added to that service env:
  - `FDB_SMTP_PASS=${FDB_SMTP_PASS_PERSON_A}`
  - `FDB_AUTO_SEND=1`
  - `FDB_AUTO_LIMIT=20`
- Redeployed compose. Verified (values not printed): `FDB_AUTO_SEND=1`, `FDB_AUTO_LIMIT=20`, `FDB_SMTP_PASS=set` on that person only; unset on the other person.
- Result: that person's weekly run executes `auto --limit 20 --send --inbox` (drip-generate + send + read replies). The other person remains manual/maintenance-only.

Security tradeoff: the Gmail App Password exists in the compose environment on the host (revocable). Do not commit it; prefer manual mode unless you accept this.

## Ops commands

```sh
docker exec fdb-<name> python3 /app/fuck_data_brokers.py status
docker exec fdb-<name> python3 /app/fuck_data_brokers.py sent all
docker exec -it fdb-<name> python3 /app/fuck_data_brokers.py reply
docker exec -it fdb-<name> python3 /app/fuck_data_brokers.py checkform
docker exec fdb-<name> python3 /app/fuck_data_brokers.py skip <ref>
```

## Notes / gotchas

- The plan's sample egress URL `catalog.digitalappendix.com` may NXDOMAIN on some networks; the tool's real registry source is `cppa.ca.gov` (worked).
- `weekly.sh` copies only `send.html`/`forms.html` to `/public`; never copy `state.json` or `.eml` drafts.
- `auto --limit 0` is deliberate for maintenance/manual mode (no new drafts). Widen only after the pilot.
- `sent all` requires a shell today; consider a LAN-bound browser terminal only if you understand the exposure.
- OMV is source of truth: apply compose/env/scheduled-task changes via the OMV UI, not by ad-hoc server edits.
