FROM ubuntu:24.04

RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends bind9 bind9-utils bind9-dnsutils \
 && rm -rf /var/lib/apt/lists/*

COPY docker-entrypoint-dns.sh /usr/local/bin/entrypoint.sh
RUN chmod 0755 /usr/local/bin/entrypoint.sh \
 && install -d -o root -g bind -m 0750 /etc/bind/tsig

EXPOSE 53/udp 53/tcp

# Sano cuando responde la SOA de lab.local (primario y secundario)
HEALTHCHECK --interval=5s --timeout=3s --start-period=10s --retries=12 \
  CMD dig +short +time=2 +tries=1 @127.0.0.1 lab.local SOA | grep -q ns1.lab.local

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
