# Cliente de pruebas: dig, dhclient (DHCPv4 y DHCPv6) y Python para SMTP, IMAP y NTP.
FROM ubuntu:24.04

RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      bind9-dnsutils isc-dhcp-client iproute2 python3 \
 && rm -rf /var/lib/apt/lists/*

ENTRYPOINT ["/bin/bash"]
