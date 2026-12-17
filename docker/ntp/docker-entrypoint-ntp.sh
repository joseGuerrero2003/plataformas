#!/bin/bash
# Arranque de chrony como servidor NTP. Se ejecuta con -x: no modifica el reloj
# del sistema, así que el contenedor no necesita la capacidad SYS_TIME.
set -euo pipefail

install -m 0644 /etc/chrony-src/chrony.conf /etc/chrony/chrony.conf
install -d -o _chrony -g _chrony -m 0750 /var/lib/chrony /run/chrony

if ! check="$(chronyd -p -f /etc/chrony/chrony.conf 2>&1)"; then
  printf '%s\n' "$check" >&2
  echo "ERROR: chrony.conf no es válido" >&2
  exit 1
fi
echo "chrony.conf válido"

echo "Iniciando chrony (servidor NTP)"
exec chronyd -d -x -f /etc/chrony/chrony.conf
