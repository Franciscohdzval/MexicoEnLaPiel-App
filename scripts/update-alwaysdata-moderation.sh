#!/bin/bash
# Update only moderation API files on an existing Alwaysdata installation.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ "$#" -ne 2 ] || ! [[ "$1" =~ ^[a-zA-Z0-9_-]+$ ]] || ! [[ "$2" == SHA256:* ]]; then
  echo "Uso: bash scripts/update-alwaysdata-moderation.sh ACCOUNT SHA256:FINGERPRINT" >&2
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
  echo "La huella no coincide con Alwaysdata. Verifícala en el panel." >&2
  exit 1
fi
echo "Huella verificada. Introduce tu contraseña SSH cuando se solicite."
tar -czf - backend/server.py backend/schema.sql backend/admin.py backend/alwaysdata_moderator.py backend/duplicates.py backend/regional_catalog.json |
  ssh -o StrictHostKeyChecking=yes -o HostKeyAlgorithms=ssh-ed25519 \
    -o UserKnownHostsFile="$known_hosts" -o PreferredAuthentications=password,keyboard-interactive \
    "$account@$host" 'set -eu
      cd "$HOME/mexico-app"
      test -f alwaysdata_wsgi.py
      test -f backend/server.py
      umask 077
      backup="$HOME/mexico-moderation-backup-$(date +%Y%m%d%H%M%S).tar.gz"
      tar -czf "$backup" backend/server.py backend/schema.sql backend/admin.py
      tar -xzf -
      echo "API actualizada. Respaldo: $backup. Reinicia el sitio WSGI en Alwaysdata."'
