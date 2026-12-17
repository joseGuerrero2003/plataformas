#!/bin/bash
# Genera .env con valores aleatorios para el laboratorio (no sobrescribe uno existente).
# Uso: ./scripts/generate-env.sh [ruta]   (por defecto .env en la raíz del repo)
# Solo usa /dev/urandom, head y tr: funciona en Linux, macOS, Codespaces y Git Bash.
set -euo pipefail

TARGET="${1:-$(cd "$(dirname "$0")/.." && pwd)/.env}"
if [ -e "$TARGET" ]; then
  echo "$TARGET ya existe; no se modifica." >&2
  exit 0
fi

# Cadena aleatoria alfanumérica de longitud $1.
rnd() {
  local s=""
  while [ "${#s}" -lt "$1" ]; do
    s+="$(head -c 64 /dev/urandom | LC_ALL=C tr -dc 'A-Za-z0-9')"
  done
  printf '%s' "${s:0:$1}"
}

password="$(rnd 20)"
if [ "${#password}" -ne 20 ]; then
  echo "ERROR: no se pudieron generar valores aleatorios." >&2
  exit 1
fi

umask 077
tmp="$TARGET.tmp.$$"
{
  echo "MAIL_USER=usuario1"
  echo "MAIL_PASSWORD=$password"
} > "$tmp"
mv "$tmp" "$TARGET"
echo "Generado $TARGET con valores aleatorios (permisos 600)."
