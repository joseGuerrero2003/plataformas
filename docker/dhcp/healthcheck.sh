#!/bin/sh
# Sano solo si Kea escucha en su puerto: UDP 67 (0043) en IPv4 o UDP 547 (0223) en IPv6
if [ "${KEA_FAMILY:-}" = 6 ]; then
  awk 'NR>1 && $2 ~ /:0223$/ {f=1} END {exit !f}' /proc/net/udp6
else
  awk 'NR>1 && $2 ~ /:0043$/ {f=1} END {exit !f}' /proc/net/udp
fi
