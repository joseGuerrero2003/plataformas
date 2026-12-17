#!/bin/bash
# Arranque de Kea DHCPv4 o DHCPv6 (KEA_FAMILY=4|6) en la interfaz KEA_INTERFACE.
# Sustituye __INTERFACE__ en la configuración, la valida con "kea-dhcpX -t"
# y ejecuta el servidor en primer plano.
set -euo pipefail

FAMILY="${KEA_FAMILY:-}"
IFACE="${KEA_INTERFACE:-eth0}"
case "$FAMILY" in
  4|6) ;;
  *) echo "ERROR: defina KEA_FAMILY=4 o KEA_FAMILY=6" >&2; exit 1 ;;
esac
[[ "$IFACE" =~ ^[A-Za-z0-9_.@-]+$ ]] || { echo "ERROR: KEA_INTERFACE inválida: '$IFACE'" >&2; exit 1; }
ip link show "$IFACE" >/dev/null 2>&1 || { echo "ERROR: la interfaz $IFACE no existe" >&2; exit 1; }
if [ "$FAMILY" = 6 ] && ! ip -6 addr show dev "$IFACE" scope link | grep -q inet6; then
  echo "ERROR: $IFACE no tiene dirección IPv6 de enlace local; ¿la red de Docker tiene IPv6 habilitado?" >&2
  exit 1
fi

SRC=/etc/kea/src
RUNTIME=/etc/kea/runtime
CONF="$RUNTIME/kea-dhcp$FAMILY.conf"
install -d -m 0755 "$RUNTIME" /run/kea /var/lib/kea
export KEA_LOCKFILE_DIR=/run/kea KEA_PIDFILE_DIR=/run/kea

sed "s/__INTERFACE__/$IFACE/g" "$SRC/kea-dhcp$FAMILY.conf" > "$CONF"

# kea-dhcpX -t escribe los errores en stdout: se muestran solo si falla
if ! check="$("kea-dhcp$FAMILY" -t "$CONF" 2>&1)"; then
  printf '%s\n' "$check" >&2
  echo "ERROR: $CONF no es válido" >&2
  exit 1
fi
echo "kea-dhcp$FAMILY.conf válido"

echo "Iniciando Kea DHCPv$FAMILY en $IFACE"
exec "kea-dhcp$FAMILY" -c "$CONF"
