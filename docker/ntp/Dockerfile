FROM ubuntu:24.04

RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends chrony \
 && rm -rf /var/lib/apt/lists/*

COPY docker-entrypoint-ntp.sh /usr/local/bin/entrypoint.sh
RUN chmod 0755 /usr/local/bin/entrypoint.sh

EXPOSE 123/udp

# Sano solo si chronyd escucha en UDP 123 (007B), por IPv4 o IPv6
HEALTHCHECK --interval=5s --timeout=3s --start-period=10s --retries=3 \
  CMD cat /proc/net/udp /proc/net/udp6 2>/dev/null | awk 'NR>1 && $2 ~ /:007B$/ {f=1} END {exit !f}'

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
