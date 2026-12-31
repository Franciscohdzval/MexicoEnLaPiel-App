#!/bin/bash
# Upload only the approved API files. SSH prompts you for your existing password.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ "$#" -ne 2 ] || ! [[ "$1" =~ ^[a-zA-Z0-9_-]+$ ]] || ! [[ "$2" == SHA256:* ]]; then
  echo "Usage: bash scripts/deploy-alwaysdata.sh ACCOUNT SHA256:FINGERPRINT" >&2
  exit 1
fi
account=$1
expected=$2
host="ssh-${account}.alwaysdata.net"
known_hosts=$(mktemp "${TMPDIR:-/tmp}/alwaysdata-host.XXXXXX")
trap 'rm -f -- "$known_hosts"' EXIT
ssh-keyscan -T 8 -t ed25519 "$host" > "$known_hosts" 2>/dev/null
actual=$(ssh-keygen -lf "$known_hosts" -E sha256 | awk '{print $2}')
if [ "$actual" != "$expected" ]; then
  echo "Host fingerprint differs from the Alwaysdata dashboard. Stop and verify it there." >&2
  exit 1
fi
echo "Verified Alwaysdata host key. Enter your existing SSH password when prompted."
tar -czf - alwaysdata_wsgi.py backend/__init__.py backend/database.py backend/server.py \
  backend/schema.sql backend/duplicates.py backend/regional_catalog.json backend/requirements.txt backend/init_db.py backend/admin.py backend/migrate_sqlite.py |
  ssh -o StrictHostKeyChecking=yes -o HostKeyAlgorithms=ssh-ed25519 \
    -o UserKnownHostsFile="$known_hosts" -o PreferredAuthentications=password,keyboard-interactive \
    "$account@$host" 'set -e; umask 077; test ! -e "$HOME/mexico-app" || { echo "Directory already exists; stopping to avoid overwriting it." >&2; exit 1; }; mkdir "$HOME/mexico-app"; tar -xzf - -C "$HOME/mexico-app"; python -m venv "$HOME/mexico-app/.venv"; "$HOME/mexico-app/.venv/bin/python" -m pip install -r "$HOME/mexico-app/backend/requirements.txt"; echo "API files and Python dependencies installed."'
