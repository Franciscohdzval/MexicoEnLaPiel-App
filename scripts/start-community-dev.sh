#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v python3 >/dev/null 2>&1; then
  echo "Instala Python 3 antes de iniciar el servicio." >&2
  exit 1
fi
if [ ! -x .venv/bin/python ]; then
  python3 -m venv .venv
fi
if ! .venv/bin/python -c 'import PIL' >/dev/null 2>&1; then
  .venv/bin/python -m pip install -r backend/requirements.txt
fi
echo "Servicio local para el simulador: http://localhost:8080"
echo "Mantén esta terminal abierta mientras pruebas la app."
exec .venv/bin/python -m backend.server
