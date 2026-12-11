#!/bin/sh
set -u

cd /app || exit 1

LIMIT="${FDB_AUTO_LIMIT:-0}"
if [ "${FDB_AUTO_SEND:-0}" = "1" ] && [ -n "${FDB_SMTP_PASS:-}" ]; then
  # Drip-generate + send + read inbox. Password comes from env (compose secret/env), never from disk/args.
  python3 /app/fuck_data_brokers.py auto --limit "$LIMIT" --send --inbox > /state/last-run.txt 2>&1
else
  # Maintenance only: refresh the broker list, write reminders, rebuild pages.
  # --limit 0 is deliberate — it never writes new letters.
  python3 /app/fuck_data_brokers.py auto --limit 0 > /state/last-run.txt 2>&1
fi
python3 /app/fuck_data_brokers.py status      >> /state/last-run.txt 2>&1

# Publish only the two generated pages. Never the .eml drafts, never state.json.
cp -f /state/outbox/send.html  /public/index.html
cp -f /state/outbox/forms.html /public/forms.html
chmod 0644 /public/index.html /public/forms.html

# Weekly digest.
if [ -n "${NTFY_TOPIC:-}" ]; then
  python3 - <<'PY'
import os, urllib.request
body = open('/state/last-run.txt', 'rb').read()[-3500:]
req = urllib.request.Request(
    'https://ntfy.sh/' + os.environ['NTFY_TOPIC'],
    data=body,
    headers={'Title': 'Data brokers: weekly run', 'Tags': 'lock', 'Priority': 'low'},
)
urllib.request.urlopen(req, timeout=20)
PY
fi

cat /state/last-run.txt
