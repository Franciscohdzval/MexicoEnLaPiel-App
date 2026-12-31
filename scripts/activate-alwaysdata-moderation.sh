#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [ "$#" -ne 1 ] || ! [[ "$1" == SHA256:* ]]; then
  echo "Uso: bash scripts/activate-alwaysdata-moderation.sh SHA256:FINGERPRINT" >&2
  exit 1
fi
host=ssh-mexicoenlapiel.alwaysdata.net
dir=$(mktemp -d /tmp/admod.XXXXXX)
socket="$dir/socket"
known="$dir/known_hosts"
cleanup() {
  ssh -S "$socket" -O exit "mexicoenlapiel@$host" >/dev/null 2>&1 || true
  rm -f -- "$known" "$socket"
  rmdir "$dir" 2>/dev/null || true
}
trap cleanup EXIT
ssh-keyscan -T 8 -t ed25519 "$host" > "$known" 2>/dev/null
actual=$(ssh-keygen -lf "$known" -E sha256 | awk '{print $2}')
if [ "$actual" != "$1" ]; then
  echo "La huella SSH no coincide. Operación detenida." >&2
  exit 1
fi
echo "Huella verificada. Introduce la contraseña SSH de Alwaysdata."
ssh -M -S "$socket" -fN -o StrictHostKeyChecking=yes -o HostKeyAlgorithms=ssh-ed25519 \
  -o UserKnownHostsFile="$known" -o PreferredAuthentications=password,keyboard-interactive "mexicoenlapiel@$host"
tar -czf - backend/server.py backend/schema.sql backend/admin.py backend/alwaysdata_moderator.py backend/duplicates.py backend/regional_catalog.json |
  ssh -S "$socket" -o ControlMaster=no "mexicoenlapiel@$host" 'set -eu
    cd "$HOME/mexico-app"
    test -f alwaysdata_wsgi.py
    umask 077
    tar -czf "$HOME/mexico-moderation-backup-$(date +%Y%m%d%H%M%S).tar.gz" backend/server.py backend/schema.sql backend/admin.py
    tar -xzf -
    echo "API actualizada."'
echo "Introduce la contraseña de PostgreSQL cuando se solicite. Comprueba el correo de @fhzv antes de confirmar."
ssh -tt -S "$socket" -o ControlMaster=no "mexicoenlapiel@$host" \
  'cd "$HOME/mexico-app" && .venv/bin/python -m backend.alwaysdata_moderator --account mexicoenlapiel --database mexicoenlapiel_community fhzv'
echo "Activación terminada. Reinicia el sitio Python WSGI desde el panel de Alwaysdata."
