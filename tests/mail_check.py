#!/usr/bin/env python3
"""Pruebas de correo contra Postfix (SMTP) y Dovecot (IMAP), por IPv4 o IPv6.

Uso: mail_check.py <accion> <servidor> [token]
  entregar <servidor> <token>  envía un correo a MAIL_USER@lab.local
  relay <servidor>             intenta reenviar a un dominio externo
  imap-sin-tls <servidor>      intenta iniciar sesión IMAP sin STARTTLS
  imap-tls <servidor> <token>  inicia sesión con STARTTLS y busca el correo
Lee MAIL_USER y MAIL_PASSWORD del entorno. Nunca imprime la contraseña.
"""
import imaplib
import os
import smtplib
import ssl
import sys
import time
from email.message import EmailMessage

DOMAIN = "lab.local"


def message(to: str, token: str) -> EmailMessage:
    msg = EmailMessage()
    msg["From"] = f"tester@{DOMAIN}"
    msg["To"] = to
    msg["Subject"] = f"prueba {token}"
    msg.set_content("Correo de prueba del laboratorio Dual Stack.\n")
    return msg


def entregar(host: str, token: str) -> str:
    to = f"{os.environ['MAIL_USER']}@{DOMAIN}"
    with smtplib.SMTP(host, 25, timeout=10) as smtp:
        smtp.ehlo("tester.lab.local")
        refused = smtp.send_message(message(to, token))
    return "aceptado" if not refused else f"rechazado: {refused}"


def relay(host: str) -> str:
    try:
        with smtplib.SMTP(host, 25, timeout=10) as smtp:
            smtp.ehlo("tester.lab.local")
            smtp.send_message(message("alguien@example.com", "relay"))
    except smtplib.SMTPRecipientsRefused as e:
        code = next(iter(e.recipients.values()))[0]
        return "rechazado" if code >= 400 else f"código {code}"
    return "aceptado"


def imap_sin_tls(host: str) -> str:
    with imaplib.IMAP4(host, 143, timeout=10) as imap:
        caps = imap.capabilities
        try:
            imap.login(os.environ["MAIL_USER"], os.environ["MAIL_PASSWORD"])
        except imaplib.IMAP4.error:
            return "login-rechazado" if "LOGINDISABLED" in caps else "rechazado-sin-LOGINDISABLED"
    return "login-aceptado"


def imap_tls(host: str, token: str) -> str:
    # Certificado autofirmado del laboratorio: se cifra sin verificar la CA
    ctx = ssl.create_default_context()
    ctx.check_hostname = False
    ctx.verify_mode = ssl.CERT_NONE
    with imaplib.IMAP4(host, 143, timeout=10) as imap:
        imap.starttls(ssl_context=ctx)
        try:
            imap.login(os.environ["MAIL_USER"], os.environ["MAIL_PASSWORD"])
        except imaplib.IMAP4.error:
            return "login-fallido"
        for _ in range(15):  # la entrega local es asíncrona
            imap.select("INBOX", readonly=True)
            _typ, data = imap.search(None, "SUBJECT", f'"prueba {token}"')
            if data and data[0].split():
                return "encontrado"
            time.sleep(1)
    return "no-encontrado"


def main() -> None:
    action, host = sys.argv[1], sys.argv[2]
    token = sys.argv[3] if len(sys.argv) > 3 else ""
    try:
        if action == "entregar":
            print(entregar(host, token))
        elif action == "relay":
            print(relay(host))
        elif action == "imap-sin-tls":
            print(imap_sin_tls(host))
        elif action == "imap-tls":
            print(imap_tls(host, token))
        else:
            print(f"acción desconocida: {action}")
    except (OSError, smtplib.SMTPException, imaplib.IMAP4.error) as e:
        print(f"error: {type(e).__name__}")


if __name__ == "__main__":
    main()
