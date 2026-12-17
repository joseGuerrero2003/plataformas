#!/bin/bash
# Arranque del servidor de correo: Postfix (SMTP) y Dovecot (IMAP).
#
# - Crea el buzón de laboratorio MAIL_USER con la contraseña MAIL_PASSWORD
#   (variables de entorno, desde .env). Los valores nunca se imprimen.
# - Genera un certificado autofirmado para STARTTLS en cada arranque.
# - Copia la configuración montada en /etc/mail-src con permisos 0644: en Docker
#   Desktop para Windows los archivos montados aparecen con permisos 777.
# - Si Postfix o Dovecot terminan, el contenedor termina (y Docker lo reinicia).
set -euo pipefail

: "${MAIL_USER:?Defina MAIL_USER}"
: "${MAIL_PASSWORD:?Defina MAIL_PASSWORD}"
[[ "$MAIL_USER" =~ ^[a-z][a-z0-9_-]{2,31}$ ]] \
  || { echo "ERROR: MAIL_USER debe tener 3-32 caracteres en minúscula (a-z, 0-9, _ o -)" >&2; exit 1; }
[[ "$MAIL_PASSWORD" =~ ^[A-Za-z0-9._@+-]+$ ]] \
  || { echo "ERROR: MAIL_PASSWORD contiene caracteres no permitidos" >&2; exit 1; }
[ "${#MAIL_PASSWORD}" -ge 12 ] || { echo "ERROR: MAIL_PASSWORD debe tener al menos 12 caracteres" >&2; exit 1; }
case "$MAIL_PASSWORD" in *reemplace*) echo "ERROR: .env tiene los valores de ejemplo; ejecute scripts/generate-env.sh" >&2; exit 1 ;; esac

SRC=/etc/mail-src
install -m 0644 "$SRC/postfix-main.cf" /etc/postfix/main.cf
install -m 0644 "$SRC/dovecot.conf" /etc/dovecot/dovecot.conf
echo "lab.local" > /etc/mailname

# Certificado autofirmado para mail.lab.local (solo laboratorio)
install -d -m 0755 /etc/ssl/lab
if [ ! -s /etc/ssl/lab/mail.key ]; then
  umask 077
  openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj "/CN=mail.lab.local" \
    -addext "subjectAltName=DNS:mail.lab.local" \
    -keyout /etc/ssl/lab/mail.key -out /etc/ssl/lab/mail.crt 2>/dev/null
  umask 022
  chmod 0644 /etc/ssl/lab/mail.crt
fi

# Buzón de laboratorio (usuario del sistema, sin shell)
if ! id -u "$MAIL_USER" >/dev/null 2>&1; then
  useradd -m -s /usr/sbin/nologin "$MAIL_USER"
fi
printf '%s:%s\n' "$MAIL_USER" "$MAIL_PASSWORD" | chpasswd
install -d -o "$MAIL_USER" -g "$MAIL_USER" -m 0700 "/home/$MAIL_USER/Maildir"

# Postfix en contenedor: sin chroot y con alias generados
postconf -F '*/*/chroot = n'
newaliases
postfix check
doveconf -n >/dev/null

echo "Iniciando Dovecot (IMAP) y Postfix (SMTP)"
dovecot -F &
dovecot_pid=$!
postfix start-fg &
postfix_pid=$!
# docker stop: detiene ambos servicios y sale sin error
trap 'kill -TERM "$dovecot_pid" "$postfix_pid" 2>/dev/null; wait; exit 0' TERM INT
# Termina en cuanto cualquiera de los dos se detenga
status=0
wait -n "$dovecot_pid" "$postfix_pid" || status=$?
echo "ERROR: un servicio de correo terminó (código $status)" >&2
kill -TERM "$dovecot_pid" "$postfix_pid" 2>/dev/null || true
[ "$status" -ne 0 ] || status=1
exit "$status"
