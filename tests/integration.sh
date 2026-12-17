#!/bin/bash
# Pruebas de integración del laboratorio Dual Stack contra los servicios reales.
# Se ejecuta desde el contenedor "tester" (docker compose run --rm tester
# /tests/integration.sh), que está en 192.168.100.60 y fd00:100:100::60.
#
# Variables: MAIL_USER y MAIL_PASSWORD (obligatorias), TSIG_KEYFILE, IFACE.
# IPV6_TESTS=0 omite las pruebas que usan transporte IPv6 (y las informa como
# omitidas); en Docker y en el CI deben ejecutarse todas.
set -uo pipefail

DOMAIN=lab.local
NS1=192.168.100.10; NS1_6=fd00:100:100::10
NS2=192.168.100.11; NS2_6=fd00:100:100::11
MAIL=192.168.100.20; MAIL_6=fd00:100:100::20
NTP=192.168.100.30; NTP_6=fd00:100:100::30
IFACE="${IFACE:-eth0}"
TSIG_KEYFILE="${TSIG_KEYFILE:-/tsig/transfer.key}"
IPV6_TESTS="${IPV6_TESTS:-1}"
DIR="$(cd "$(dirname "$0")" && pwd)"
: "${MAIL_USER:?}" "${MAIL_PASSWORD:?}"

PASS=0; FAIL=0; SKIP=0
ok()   { echo "  [PASS] $1"; PASS=$((PASS+1)); }
bad()  { echo "  [FAIL] $1"; FAIL=$((FAIL+1)); }
check() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (esperado: '$3', obtenido: '$2')"; fi; }
v6() { # $1 descripción; el resto se ejecuta solo si IPV6_TESTS=1
  if [ "$IPV6_TESTS" = 1 ]; then "${@:2}"; else echo "  [OMITIDA] $1 (IPV6_TESTS=0)"; SKIP=$((SKIP+1)); fi
}
q() { dig +short +time=2 +tries=2 "@$1" "$2" "$3" | grep -v '^;' | sort | tr '\n' ' ' | sed 's/ $//'; }
ptr() { dig +short +time=2 +tries=2 "@$1" -x "$2"; }

echo "== DNS: registros A/AAAA, MX y reversas en ns1 y ns2 (consultas por IPv4)"
for ns in "$NS1" "$NS2"; do
  check "$ns  A ns1.$DOMAIN"         "$(q "$ns" "ns1.$DOMAIN" A)"      "192.168.100.10"
  check "$ns  AAAA ns1.$DOMAIN"      "$(q "$ns" "ns1.$DOMAIN" AAAA)"   "fd00:100:100::10"
  check "$ns  A mail.$DOMAIN"        "$(q "$ns" "mail.$DOMAIN" A)"     "192.168.100.20"
  check "$ns  AAAA mail.$DOMAIN"     "$(q "$ns" "mail.$DOMAIN" AAAA)"  "fd00:100:100::20"
  check "$ns  AAAA ntp.$DOMAIN"      "$(q "$ns" "ntp.$DOMAIN" AAAA)"   "fd00:100:100::30"
  check "$ns  MX $DOMAIN"            "$(q "$ns" "$DOMAIN" MX)"         "10 mail.$DOMAIN."
  check "$ns  NS $DOMAIN"            "$(q "$ns" "$DOMAIN" NS)"         "ns1.$DOMAIN. ns2.$DOMAIN."
  check "$ns  PTR 192.168.100.20"    "$(ptr "$ns" 192.168.100.20)"    "mail.$DOMAIN."
  check "$ns  PTR fd00:100:100::30"  "$(ptr "$ns" fd00:100:100::30)"  "ntp.$DOMAIN."
done

echo "== DNS: consultas por transporte IPv6"
v6 "ns1 por IPv6" check "$NS1_6  A mail.$DOMAIN" "$(q "$NS1_6" "mail.$DOMAIN" A 2>/dev/null)" "192.168.100.20"
v6 "ns2 por IPv6" check "$NS2_6  AAAA ns1.$DOMAIN" "$(q "$NS2_6" "ns1.$DOMAIN" AAAA 2>/dev/null)" "fd00:100:100::10"

echo "== DNS: secundario sincronizado y transferencias con TSIG"
serial() { dig +short +time=2 +tries=1 "@$1" "$2" SOA 2>/dev/null | grep -v '^;' | awk 'NF==7 {print $3}'; }
is_num() { [[ "$1" =~ ^[0-9]+$ ]]; }
for _ in $(seq 1 30); do
  s1="$(serial "$NS1" "$DOMAIN")"; s2="$(serial "$NS2" "$DOMAIN")"
  is_num "$s1" && [ "$s1" = "$s2" ] && break; sleep 2
done
if is_num "$s1" && [ "$s1" = "$s2" ]; then ok "serial de $DOMAIN igual en primario y secundario ($s1)"; else bad "serial distinto o ilegible: primario '$s1', secundario '$s2'"; fi
if dig +time=3 +tries=1 "@$NS1" "$DOMAIN" AXFR | grep -q "Transfer failed"; then
  ok "AXFR sin llave TSIG: rechazada"
else
  bad "AXFR sin llave TSIG: NO fue rechazada"
fi
if [ -r "$TSIG_KEYFILE" ]; then
  n=$(dig +time=3 +tries=1 -k "$TSIG_KEYFILE" "@$NS1" "$DOMAIN" AXFR | grep -cE "IN\s+(A|AAAA)\s")
  if [ "$n" -ge 13 ]; then ok "AXFR con llave TSIG: aceptada ($n registros A/AAAA)"; else bad "AXFR con llave TSIG: falló ($n registros)"; fi
else
  bad "no se puede leer la llave TSIG en $TSIG_KEYFILE"
fi
if dig +time=3 +tries=1 -k "$TSIG_KEYFILE" "@$NS2" "$DOMAIN" AXFR | grep -q "Transfer failed"; then
  ok "el secundario no transfiere zonas a nadie"
else
  bad "el secundario permitió una transferencia"
fi

echo "== DNS: DNSSEC"
rrsig() { dig +dnssec +time=2 "@$1" "$DOMAIN" SOA | grep -c RRSIG; }
for _ in $(seq 1 30); do [ "$(rrsig "$NS1")" -ge 1 ] && [ "$(rrsig "$NS2")" -ge 1 ] && break; sleep 2; done
if [ "$(rrsig "$NS1")" -ge 1 ]; then ok "zona $DOMAIN firmada (RRSIG en el primario)"; else bad "zona $DOMAIN sin firma RRSIG"; fi
if [ "$(dig +short +time=2 "@$NS1" "$DOMAIN" DNSKEY | wc -l)" -ge 1 ]; then ok "DNSKEY publicada"; else bad "sin DNSKEY"; fi
if [ "$(rrsig "$NS2")" -ge 1 ]; then ok "el secundario sirve la zona firmada"; else bad "el secundario no tiene la zona firmada"; fi

echo "== DNS64 (prefijo 64:ff9b:1::/96)"
# legacy.lab.local solo tiene A 192.168.100.200 = c0a8:64c8 en hexadecimal
check "ns1 sintetiza AAAA para un host solo IPv4" "$(q "$NS1" "legacy.$DOMAIN" AAAA)" "64:ff9b:1::c0a8:64c8"
check "ns1 no sintetiza si el host tiene AAAA real" "$(q "$NS1" "mail.$DOMAIN" AAAA)" "fd00:100:100::20"
check "ns2 (sin DNS64) no sintetiza" "$(q "$NS2" "legacy.$DOMAIN" AAAA)" ""

echo "== DHCPv4 (Kea)"
LEASES=$(mktemp)
# -sf /bin/true: se pide un lease sin reconfigurar la interfaz del cliente de pruebas
if timeout 40 dhclient -4 -1 -sf /bin/true -lf "$LEASES" -pf /tmp/dhclient4.pid "$IFACE" >/dev/null 2>&1; then
  addr=$(grep -m1 "fixed-address" "$LEASES" | awk '{print $2}' | tr -d ';')
  opt() { grep -m1 "option $1 " "$LEASES" | sed -E "s/.*option $1 \"?([^\";]+)\"?;/\1/"; }
  last=${addr##*.}
  if [[ "$addr" == 192.168.100.* ]] && [ "$last" -ge 100 ] && [ "$last" -le 199 ]; then ok "lease $addr dentro del pool .100-.199"; else bad "lease fuera del pool: '$addr'"; fi
  check "opción domain-name-servers" "$(opt domain-name-servers)" "192.168.100.10,192.168.100.11"
  check "opción domain-name" "$(opt domain-name)" "$DOMAIN"
  check "opción ntp-servers" "$(opt ntp-servers)" "192.168.100.30"
  dhclient -4 -r -sf /bin/true -lf "$LEASES" -pf /tmp/dhclient4.pid "$IFACE" >/dev/null 2>&1 || true
else
  bad "no se obtuvo un lease DHCPv4 en $IFACE"
fi
rm -f "$LEASES"

echo "== DHCPv6 (Kea)"
dhcp6_tests() {
  local leases addr
  leases=$(mktemp)
  if timeout 40 dhclient -6 -1 -sf /bin/true -lf "$leases" -pf /tmp/dhclient6.pid "$IFACE" >/dev/null 2>&1; then
    addr=$(grep -m1 "iaaddr" "$leases" | awk '{print $2}')
    opt6() { grep -m1 "option dhcp6.$1 " "$leases" | sed -E "s/.*option dhcp6.$1 \"?([^\";]+)\"?;/\1/"; }
    if python3 -c "import ipaddress,sys; a=ipaddress.ip_address(sys.argv[1]); sys.exit(not ipaddress.ip_address('fd00:100:100::100') <= a <= ipaddress.ip_address('fd00:100:100::1ff'))" "$addr" 2>/dev/null; then
      ok "lease $addr dentro del pool ::100-::1ff"
    else
      bad "lease DHCPv6 fuera del pool: '$addr'"
    fi
    check "opción dhcp6.name-servers" "$(opt6 name-servers)" "fd00:100:100::10,fd00:100:100::11"
    check "opción dhcp6.domain-search" "$(opt6 domain-search | sed 's/\.$//')" "$DOMAIN"
    check "opción dhcp6.sntp-servers" "$(opt6 sntp-servers)" "fd00:100:100::30"
    dhclient -6 -r -sf /bin/true -lf "$leases" -pf /tmp/dhclient6.pid "$IFACE" >/dev/null 2>&1 || true
  else
    bad "no se obtuvo un lease DHCPv6 en $IFACE"
  fi
  rm -f "$leases"
}
v6 "DHCPv6: lease y opciones" dhcp6_tests

echo "== Correo (Postfix + Dovecot)"
mailc() { python3 "$DIR/mail_check.py" "$@"; }
token4="v4-$RANDOM$RANDOM"
check "SMTP por IPv4: entrega a $MAIL_USER@$DOMAIN" "$(mailc entregar "$MAIL" "$token4")" "aceptado"
check "SMTP: no es relay abierto (dominio externo rechazado)" "$(mailc relay "$MAIL")" "rechazado"
check "IMAP sin STARTTLS: inicio de sesión rechazado" "$(mailc imap-sin-tls "$MAIL")" "login-rechazado"
check "IMAP con STARTTLS: inicio de sesión y correo recibido" "$(mailc imap-tls "$MAIL" "$token4")" "encontrado"
mail_v6() {
  local token6="v6-$RANDOM$RANDOM"
  check "SMTP por IPv6: entrega a $MAIL_USER@$DOMAIN" "$(mailc entregar "$MAIL_6" "$token6")" "aceptado"
  check "IMAP por IPv6: correo recibido" "$(mailc imap-tls "$MAIL_6" "$token6")" "encontrado"
}
v6 "correo por IPv6" mail_v6

echo "== NTP (chrony)"
check "NTP por IPv4: hora válida de ntp.$DOMAIN" "$(python3 "$DIR/ntp_check.py" "$NTP")" "valido"
v6 "NTP por IPv6" check "NTP por IPv6: hora válida de ntp.$DOMAIN" "$(python3 "$DIR/ntp_check.py" "$NTP_6" 2>&1)" "valido"

echo ""
if [ "$SKIP" -gt 0 ]; then
  echo "Resultado: $PASS pruebas superadas, $FAIL fallidas, $SKIP grupos omitidos"
else
  echo "Resultado: $PASS pruebas superadas, $FAIL fallidas"
fi
[ "$FAIL" -eq 0 ]
