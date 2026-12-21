# OMV Data-Broker Removal Deployment

A small, reproducible deployment for running [f*ck Data Brokers](https://databrokers.dev/) ([source](https://github.com/gary23w/f-ck_data_brokers)) on an OpenMediaVault (OMV) host for a household (one container per person). It generates data-broker deletion/opt-out letters, tracks requests, and publishes only the generated send/forms pages on the LAN.

This repo is a sanitized write-up of a real deployment: configs/examples are included, but personal information (names, emails, IPs, hostnames, tokens, passwords) is replaced with placeholders.

## What this does

- Runs the upstream tool (pure-stdlib Python CLI) in idle `python:3.12-slim` containers (one per person).
- Keeps each person's state isolated in its own `FDB_HOME` (`state.json`, outbox, lock, run log).
- Publishes **only** the generated `send.html` / `forms.html` via Caddy on the **LAN** (no public tunnel, no DNS record).
- Runs a weekly job via OMV Scheduled Task (`docker exec ... weekly.sh`) to refresh the broker list, write reminders, rebuild pages, and post an ntfy digest.
- Supports two modes:
  - **Manual-send (default/recommended first):** generate/review letters, send from each person's own mailbox via the send page, then record `sent all`. No mailbox credentials on the server.
  - **Auto-send (opt-in per person):** drip-generate + SMTP send + IMAP inbox reading using a Gmail App Password stored in the compose environment (not in git). Use only when you intentionally accept that tradeoff.

> Legal/expectations note: the tool targets brokers registered with CA/OR/TX. For residents of a state without a comprehensive consumer privacy statute (e.g. Ohio, the original deployment), the request is typically policy/registry-pressure based (the tool uses its `us_other` path), not a statutory deletion right. Expect mixed compliance.

## Architecture

```text
OMV Scheduled Task (weekly, per person, user root)
        |  docker exec fdb-<name> sh /opt/fdb/weekly.sh
        v
fdb-<name>   python:3.12-slim, sleep infinity, no ports (exec target)
  /app      <- appdata/fdb/app          (upstream checkout, read-only)
  /opt/fdb  <- appdata/fdb/bin          (weekly.sh, read-only)
  /state    <- appdata/fdb/home/<name>  FDB_HOME (state.json 0600, outbox/, lock, last-run.txt)
  /public   <- appdata/fdb/public/<name> (only send/forms HTML copied here)
        |  weekly.sh copies send.html/forms.html only
        v
fdb-pages    caddy:2-alpine file-server
  <LAN_IP>:8085 -> /srv  (read-only mount of appdata/fdb/public)
```

## Repo contents

- `bin/weekly.sh` — weekly job script (runs inside the container; supports manual-only and auto-send modes).
- `examples/docker-compose.yml` — sanitized compose example (OMV Compose plugin style, with plain-docker notes).
- `.env.example` — environment values (ntfy topics; optional SMTP app password placeholder).
- `docs/deployment-notes.md` — sanitized deployment/ops notes and the actual step-by-step record.

## Quick start (OMV)

1. **Create the data tree** on the `appdata` share (owned/writable by the container user, e.g. `appuser:users`):
   ```text
   appdata/fdb/
     app/                 # upstream tool checkout
     bin/weekly.sh
     home/<person-a>/     # FDB_HOME (private)
     home/<person-b>/
     public/<person-a>/   # only generated pages
     public/<person-b>/
   ```
2. **Put the upstream tool in `app/`** (clone on a workstation, then copy into the share; don't run git on the OMV host):
   ```sh
   git clone https://github.com/gary23w/f-ck_data_brokers /tmp/fdb
   git -C /tmp/fdb rev-parse HEAD   # record the pinned commit
   # copy /tmp/fdb/* into appdata/fdb/app/
   ```
3. **Copy `bin/weekly.sh`** from this repo to `appdata/fdb/bin/weekly.sh`.
4. **Create the compose file** in OMV (Services > Compose > Files) using `examples/docker-compose.yml` as a reference. Bind the port to `<LAN_IP>:8085` (not `0.0.0.0`).
5. **Set environment values** (OMV Compose Environment field) from `.env.example`. Generate ntfy topics with `openssl rand -hex 16` (treat as secrets).
6. **Start/Up** the compose file in OMV.
7. **Initialize each profile** (interactive; run in an OMV shell):
   ```sh
   docker exec -it fdb-person-a python3 /app/fuck_data_brokers.py setup
   docker exec -it fdb-person-a python3 /app/fuck_data_brokers.py brokers
   docker exec -it fdb-person-a python3 /app/fuck_data_brokers.py status
   ```
8. **Generate a pilot batch** (example name-match list; adjust to your needs), publish pages, then send/review:
   ```sh
   docker exec -it fdb-person-a sh -c 'for n in spokeo whitepages beenverified intelius nuwber peekyou checkpeople unmask \
     truthfinder peoplefinders peoplewhiz information.com publicrecords \
     acxiom lexisnexis experian epsilon zoominfo corelogic melissa; do
     python3 /app/fuck_data_brokers.py letters --limit 5 --match "$n"
   done'
   docker exec fdb-person-a sh /opt/fdb/weekly.sh
   # open http://<LAN_IP>:8085/person-a/ on the LAN, send from the person's own mailbox, then:
   docker exec fdb-person-a python3 /app/fuck_data_brokers.py sent all
   ```
9. **Schedule weekly runs** (OMV System > Scheduled Tasks, weekly, user `root`):
   ```sh
   docker exec fdb-person-a sh /opt/fdb/weekly.sh
   docker exec fdb-person-b sh /opt/fdb/weekly.sh
   ```

## Auto-send mode (optional, per person)

Manual send is the safer default (no mailbox credentials on the server; every letter reviewed). To opt a single person into auto-send + inbox reading:

1. Create a **Gmail App Password** (Google Account > Security > 2-Step Verification > App passwords). Use an app password, **not** the real account password.
2. Add it to the **OMV Compose Environment field** (not in git, not in chat):
   ```env
   FDB_SMTP_PASS_PERSON_A=<gmail-app-password>
   ```
3. Add these env vars to that person's compose service only:
   ```yaml
   - FDB_SMTP_PASS=${FDB_SMTP_PASS_PERSON_A}
   - FDB_AUTO_SEND=1
   - FDB_AUTO_LIMIT=20
   ```
4. Redeploy/Up the compose file. Verify (without printing the secret):
   ```sh
   docker exec fdb-person-a sh -lc 'echo FDB_AUTO_SEND=${FDB_AUTO_SEND:-unset}; echo FDB_AUTO_LIMIT=${FDB_AUTO_LIMIT:-unset}; [ -n "${FDB_SMTP_PASS:-}" ] && echo FDB_SMTP_PASS=set || echo FDB_SMTP_PASS=unset'
   ```

`weekly.sh` will then run `auto --limit $FDB_AUTO_LIMIT --send --inbox` for that person. People without these env vars remain on the manual/maintenance-only path.

## Verification checklist

```sh
# containers up
docker ps --filter name=fdb- --format '{{.Names}}\t{{.Status}}\t{{.Ports}}'

# tool works
docker exec fdb-person-a python3 /app/fuck_data_brokers.py --version

# egress + CA certs (real registry source)
docker exec fdb-person-a python3 -c "import urllib.request;print(urllib.request.urlopen('https://cppa.ca.gov/data_broker_registry/registry.csv',timeout=20).status)"

# pages exposed, sensitive files not exposed
curl -s -o /dev/null -w '%{http_code}\n' http://<LAN_IP>:8085/person-a/
curl -s -o /dev/null -w '%{http_code}\n' http://<LAN_IP>:8085/person-a/state.json   # expect 404
curl -s -o /dev/null -w '%{http_code}\n' http://<LAN_IP>:8085/person-a/outbox/      # expect 404
```

## Security notes

- Bind Caddy to a LAN IP, not `0.0.0.0`. The pages contain names/letter text.
- `state.json` contains personal details; it is written `0600` and must never be published or placed on a share readable by other services.
- ntfy topics and any SMTP app password are secrets. Store them in the compose environment, never in git.
- Keep `/state` and `/public` separate; only copy the two generated HTML files into `/public`.
- The upstream tool is pinned by the copied checkout commit; review upstream before updating.

## License

This repo contains deployment glue/docs/examples only. The upstream tool is [`gary23w/f-ck_data_brokers`](https://github.com/gary23w/f-ck_data_brokers) (see its license).
