#!/bin/bash
# Arranque de BIND como DNS primario o secundario (BIND_ROLE=primary|secondary).
#
# - La configuración llega montada en /etc/bind/src (solo lectura) y se copia
#   con permisos 0644: en Docker Desktop para Windows los archivos montados
#   aparecen con permisos 777.
# - Primario: genera la llave TSIG la primera vez (tsig-keygen) en el volumen
#   compartido /etc/bind/tsig y copia las zonas a un directorio escribible por
#   BIND (inline-signing escribe la versión firmada junto a la zona).
# - Secundario: espera la llave del primario (volumen de solo lectura).
# El valor de la llave nunca se imprime.
set -euo pipefail

ROLE="${BIND_ROLE:-}"
KEY_FILE=/etc/bind/tsig/transfer.key
CACHE=/var/cache/bind
SRC=/etc/bind/src

case "$ROLE" in
  primary|secondary) ;;
  *) echo "ERROR: defina BIND_ROLE=primary o BIND_ROLE=secondary" >&2; exit 1 ;;
esac

install -m 0644 -o root -g bind "$SRC/named.conf.options" /etc/bind/named.conf.options
install -m 0644 -o root -g bind "$SRC/named.conf.local" /etc/bind/named.conf.local
install -d -o bind -g bind -m 0750 "$CACHE/zones" "$CACHE/keys" "$CACHE/secondary"

if [ "$ROLE" = "primary" ]; then
  if [ ! -s "$KEY_FILE" ]; then
    umask 027
    tsig-keygen -a hmac-sha256 transfer-key > "$KEY_FILE.tmp"
    mv "$KEY_FILE.tmp" "$KEY_FILE"
    echo "Llave TSIG generada en $KEY_FILE"
  fi
  chown root:bind "$KEY_FILE"
  chmod 0640 "$KEY_FILE"
  # Zonas fuente (solo lectura) -> copia de trabajo de BIND
  for z in "$SRC"/zones/db.*; do
    install -m 0644 -o bind -g bind "$z" "$CACHE/zones/"
  done
  named-checkconf -z /etc/bind/named.conf
else
  for _ in $(seq 1 60); do
    [ -s "$KEY_FILE" ] && break
    echo "Esperando la llave TSIG del primario..."
    sleep 1
  done
  [ -s "$KEY_FILE" ] || { echo "ERROR: no apareció la llave TSIG en $KEY_FILE" >&2; exit 1; }
  named-checkconf /etc/bind/named.conf
fi

echo "Iniciando BIND ($ROLE)"
exec named -g -u bind -c /etc/bind/named.conf
