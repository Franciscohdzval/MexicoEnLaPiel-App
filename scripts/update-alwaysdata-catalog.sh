#!/bin/bash
# Update the existing API without touching credentials or the database.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ "$#" -ne 2 ] || ! [[ "$1" =~ ^[a-zA-Z0-9_-]+$ ]] || ! [[ "$2" == SHA256:* ]]; then
  echo "Uso: bash scripts/update-alwaysdata-catalog.sh ACCOUNT SHA256:FINGERPRINT" >&2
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
  echo "La huella no coincide. Comprueba Acceso remoto → SSH/SFTP en Alwaysdata." >&2
  exit 1
fi
echo "Huella verificada. Introduce tu contraseña SSH cuando se solicite."
tar -czf - backend/server.py backend/duplicates.py backend/regional_catalog.json backend/schema.sql |
  ssh -o StrictHostKeyChecking=yes -o HostKeyAlgorithms=ssh-ed25519 \
    -o UserKnownHostsFile="$known_hosts" -o PreferredAuthentications=password,keyboard-interactive,publickey \
    "$account@$host" 'set -eu
      cd "$HOME/mexico-app"
      test -f alwaysdata_wsgi.py
      test -f backend/server.py
      umask 077
      incoming=$(mktemp "$HOME/mexico-update.XXXXXX")
      trap '\''rm -f -- "$incoming"'\'' EXIT
      cat > "$incoming"
      tar -tzf "$incoming" > /dev/null
      backup="$HOME/mexico-catalog-backup-$(date +%Y%m%d%H%M%S).tar.gz"
      tar -czf "$backup" backend/server.py backend/duplicates.py backend/schema.sql $(test ! -f backend/regional_catalog.json || echo backend/regional_catalog.json)
      tar -xzf "$incoming"
      echo "API actualizada. Respaldo: $backup. Reinicia el sitio WSGI en Alwaysdata."'
