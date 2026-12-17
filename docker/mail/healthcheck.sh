#!/bin/sh
# Sano solo si hay sockets TCP en escucha (estado 0A) en el puerto 25 (0019, Postfix)
# y en el 143 (008F, Dovecot), por IPv4 o IPv6
listening() {
  cat /proc/net/tcp /proc/net/tcp6 2>/dev/null \
    | awk -v p="$1" 'NR>1 && $4 == "0A" && $2 ~ (":" p "$") {f=1} END {exit !f}'
}
listening 0019 && listening 008F
