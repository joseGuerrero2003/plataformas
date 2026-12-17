# Laboratorio Dual Stack (IPv4 + IPv6): DNS, DHCP, correo y NTP

Laboratorio con los servicios básicos de una red corporativa funcionando a la vez en **IPv4 e IPv6**, ejecutados con **software real** en contenedores y verificados con **pruebas de integración automáticas** en GitHub Actions.

| Servicio | Software | Qué hace en el laboratorio |
|---|---|---|
| DNS primario (`ns1`) | BIND 9.18 | Zona `lab.local` con registros A y AAAA, firmada con DNSSEC; reversas IPv4 e IPv6; resolver con DNS64 |
| DNS secundario (`ns2`) | BIND 9.18 | Copia de las zonas por transferencia autenticada con TSIG |
| DHCPv4 / DHCPv6 | Kea 2.4 | Asignan direcciones de los pools IPv4 e IPv6 y entregan DNS, dominio y NTP |
| Correo (`mail`) | Postfix 3.8 + Dovecot 2.3 | SMTP para `@lab.local` e IMAP con STARTTLS obligatorio |
| Hora (`ntp`) | chrony 4.5 | Servidor NTP para IPv4 e IPv6 |

## Objetivo

Mostrar una red Dual Stack coherente: cada servidor tiene una dirección IPv4 y una IPv6, el DNS publica ambas, el DHCP entrega configuración en las dos familias y cada servicio responde por los dos protocolos. DNS64 permite que un cliente solo IPv6 obtenga una dirección para un servidor que solo tiene IPv4, si la red tiene un NAT64.

## Arquitectura

```
          Red "lab" de Docker: 192.168.100.0/24  +  fd00:100:100::/64
 ┌──────────────────────────────────────────────────────────────────────────────┐
 │ ns1    .10   ::10  BIND primario: lab.local (DNSSEC), reversas, resolver + DNS64│
 │                     │ AXFR/IXFR + NOTIFY firmados con TSIG                       │
 │ ns2    .11   ::11  BIND secundario (solo autoritativo)                          │
 │ dhcp4  .12   ::12  Kea DHCPv4  → pool .100-.199                                  │
 │ dhcp6  .13   ::13  Kea DHCPv6  → pool ::100-::1ff                                │
 │ mail   .20   ::20  Postfix (SMTP 25) + Dovecot (IMAP 143, STARTTLS)             │
 │ ntp    .30   ::30  chrony (NTP 123)                                             │
 │ tester .60   ::60  cliente de pruebas: dig, dhclient, Python (solo en pruebas)  │
 └──────────────────────────────────────────────────────────────────────────────┘
 Docker asigna .1-.63 y ::0-::ff a los servidores; los pools DHCP quedan fuera de esos rangos.
 Los servicios no publican puertos en el equipo anfitrión.
```

- **TSIG:** el primario genera la llave `hmac-sha256` al primer arranque en un volumen compartido; el secundario la monta en solo lectura. No está en el repositorio.
- **DNSSEC:** `dnssec-policy default` con *inline signing*; el secundario sirve la zona firmada.
- **DNS64:** `ns1` sintetiza registros AAAA con el prefijo de uso local `64:ff9b:1::/96` (RFC 8215) para nombres que solo tienen A, por ejemplo `legacy.lab.local`. `ns2` no hace DNS64.
- **Correo:** el buzón de laboratorio se crea con las credenciales de `.env`. Dovecot rechaza usuario y contraseña sin TLS, y Postfix solo acepta correo para `lab.local`: no es un relay abierto.
- **NTP:** chrony se sincroniza con `pool.ntp.org` si hay Internet; si no, sirve la hora del sistema con estrato 10. Se ejecuta sin la capacidad `SYS_TIME` (no modifica el reloj del anfitrión).

## Estructura

```
docker-compose.yml        Servicios, red Dual Stack con IP fijas y volumen de la llave TSIG
dns-primary/              named.conf.options, named.conf.local y zonas (zones/)
dns-secondary/            named.conf.options y named.conf.local
dhcp/                     kea-dhcp4.conf y kea-dhcp6.conf
mail/                     postfix-main.cf y dovecot.conf
ntp/                      chrony.conf
docker/{dns,dhcp,mail,ntp,tester}/   Dockerfile, entrypoint y healthcheck de cada imagen (Ubuntu 24.04)
tests/integration.sh      Pruebas de integración contra los servicios en ejecución
tests/mail_check.py       Pruebas SMTP e IMAP (biblioteca estándar de Python)
tests/ntp_check.py        Consulta SNTP por IPv4 o IPv6
scripts/generate-env.sh   Genera .env con credenciales aleatorias
.github/workflows/ci.yml  Validación estática + laboratorio completo + pruebas
docs/legacy/              Documentación de la versión anterior
```

## Requisitos

Docker con el plugin Compose v2 y soporte de IPv6 en redes definidas por el usuario (Docker Engine 25 o superior; Docker Desktop en Windows y macOS).

## Instalación y ejecución

```bash
./scripts/generate-env.sh                       # crea .env con credenciales aleatorias
docker compose up -d --build --wait             # construye y levanta los 6 servicios
docker compose run --rm tester /tests/integration.sh
docker compose down -v                          # apaga y borra el volumen de la llave TSIG
```

En Git Bash (Windows), anteponer `MSYS_NO_PATHCONV=1` al comando de pruebas para que Git Bash no convierta `/tests/integration.sh` en una ruta de Windows:

```bash
MSYS_NO_PATHCONV=1 docker compose run --rm tester /tests/integration.sh
```

Consultas manuales desde el contenedor de pruebas:

```bash
docker compose run --rm tester -c 'dig @fd00:100:100::10 mail.lab.local AAAA +short'
docker compose run --rm tester -c 'dig @192.168.100.10 legacy.lab.local AAAA +short'   # DNS64
docker compose run --rm tester -c 'dig +dnssec @192.168.100.11 lab.local SOA'
```

| Variable (`.env`) | Uso |
|---|---|
| `MAIL_USER` | Buzón de laboratorio (`usuario@lab.local`) |
| `MAIL_PASSWORD` | Contraseña IMAP (mínimo 12 caracteres) |

El contenedor de correo no arranca con los valores de ejemplo de `.env.example`.

## Pruebas

`tests/integration.sh` ejecuta 46 comprobaciones contra los servicios reales:

| Área | Comprobaciones |
|---|---|
| DNS (en ns1 y ns2) | A y AAAA, MX, NS, PTR IPv4 e IPv6; consultas por transporte IPv6 |
| TSIG | Mismo serial en primario y secundario; AXFR sin llave rechazada y con llave aceptada; el secundario no transfiere |
| DNSSEC | RRSIG y DNSKEY en el primario; el secundario sirve la zona firmada |
| DNS64 | AAAA sintetizada para un host solo IPv4; no se sintetiza si existe AAAA real; el secundario no sintetiza |
| DHCPv4 y DHCPv6 | Lease dentro del pool y opciones de DNS, dominio y NTP en cada familia |
| Correo | Entrega SMTP por IPv4 e IPv6; relay a un dominio externo rechazado; IMAP sin TLS rechazado; IMAP con STARTTLS recibe el correo |
| NTP | Hora válida (modo servidor, estrato 1-15, desfase menor a 5 s) por IPv4 e IPv6 |

**Dónde se ejecutaron:**

- **Servicios reales sin contenedores, solo IPv4:** BIND 9.18.39, Kea 2.4.1, Postfix 3.8.6, Dovecot 2.3.21 y chrony 4.5 (las versiones de Ubuntu 24.04), cada uno en su propio *network namespace* con las IP del compose, la configuración montada con permisos 777 (como en Docker Desktop para Windows) y los entrypoints de este repositorio. Resultado: **37/37**, con las pruebas de IPv6 omitidas porque ese entorno no tiene IPv6 (`IPV6_TESTS=0`).
- **Pruebas de control:** con un relay abierto, con IMAP sin TLS permitido, con una contraseña incorrecta, con un correo inexistente y con un servidor sin NTP, la prueba correspondiente falla. Así se comprobó que las pruebas detectan los errores que buscan.
- **Contenedores con IPv4 e IPv6 en Windows:** Docker Desktop 25.0.3 con Git Bash, construyendo las imágenes desde cero: los 6 servicios sanos y **46/46**, incluidos DHCPv6 y DNS, correo y NTP por transporte IPv6.
- **Contenedores en GitHub Actions:** el workflow `CI` construye las imágenes, levanta el compose y ejecuta las 46 pruebas en cada push y pull request. DHCPv6 y el transporte IPv6 solo se verifican ahí y en Docker.

## Seguridad

- **Sin secretos en el repositorio:** la llave TSIG se genera al arrancar; las credenciales del correo viven en `.env` (ignorado por Git) y nunca se imprimen.
- **DNS:** consultas y recursión solo desde la red del laboratorio; transferencias solo con TSIG; versión de BIND oculta.
- **Correo:** sin relay abierto; IMAP solo con TLS; certificado autofirmado generado en cada arranque; `VRFY` desactivado.
- **Contenedores:** la configuración se monta en solo lectura y los entrypoints la copian con permisos 0644; ningún servicio publica puertos en el anfitrión; NTP sin `SYS_TIME`.
- **Healthchecks reales:** cada contenedor solo se reporta sano si su servicio responde o escucha en su puerto.

## Limitaciones conocidas

- **No hay NAT64:** DNS64 sintetiza las direcciones, pero no hay un traductor que permita a un cliente solo IPv6 llegar a un servidor solo IPv4.
- **DHCPv6 asigna direcciones con estado (IA_NA):** no hay anuncios de router (SLAAC), y los clientes no reciben la ruta por defecto IPv6 por DHCPv6, que no la define.
- **Certificado autofirmado:** el cliente de pruebas cifra sin verificar la CA; en producción se usaría una CA de confianza.
- **Correo solo local:** no se envía correo a Internet ni hay autenticación SMTP para clientes.
- **`.local`:** el dominio `lab.local` se conserva de la versión anterior; `.local` está reservado para mDNS (RFC 6762), así que en una red real conviene usar otro, como `.test` o un dominio propio.

## Versión anterior (no mantenida)

Estos archivos se conservan como registro y **no forman parte del laboratorio actual**:

| Archivo o carpeta | Estado |
|---|---|
| `Vagrantfile`, `scripts/*-setup.sh`, `scripts/provision_*.sh`, `scripts/bootstrap.sh`, `scripts/client-setup.sh`, `scripts/check_dhcp_clients.sh` | Laboratorio original con Vagrant. No se mantiene (dominio distinto, imagen Ubuntu 20.04). Reemplazado por `docker-compose.yml`. |
| `dns-primary/db.lab.local`, `dns-primary/generate-dnssec.sh` | Zona y firma manual usadas por el flujo de Vagrant. La zona actual está en `dns-primary/zones/`. |
| `docs/legacy/` | Documentación anterior: README, guía de demo, implementación técnica, inicio con Docker y comandos de presentación. Describe una versión con la red solo IPv4. |
