#!/usr/bin/env python3
"""Consulta SNTP (RFC 4330) a un servidor NTP, por IPv4 o IPv6.

Uso: ntp_check.py <servidor>
Imprime "valido" si responde en modo servidor, con estrato 1-15 y una hora a
menos de 5 segundos del reloj local; si no, una descripción del problema.
"""
import socket
import struct
import sys
import time

NTP_EPOCH = 2208988800  # segundos entre 1900-01-01 y 1970-01-01


def main() -> None:
    host = sys.argv[1]
    family = socket.AF_INET6 if ":" in host else socket.AF_INET
    packet = b"\x23" + 47 * b"\0"  # LI=0, versión 4, modo 3 (cliente)
    with socket.socket(family, socket.SOCK_DGRAM) as s:
        s.settimeout(3)
        for _ in range(3):
            try:
                s.sendto(packet, (host, 123))
                data, _addr = s.recvfrom(512)
                break
            except socket.timeout:
                continue
        else:
            print("sin-respuesta")
            return
    if len(data) < 48:
        print(f"respuesta corta ({len(data)} bytes)")
        return
    mode = data[0] & 0x7
    stratum = data[1]
    secs, frac = struct.unpack("!II", data[40:48])
    offset = (secs - NTP_EPOCH + frac / 2**32) - time.time()
    if mode != 4:
        print(f"modo {mode} (se esperaba 4, servidor)")
    elif not 1 <= stratum <= 15:
        print(f"estrato {stratum} (sin sincronizar)")
    elif abs(offset) > 5:
        print(f"desfase de {offset:.1f} s")
    else:
        print("valido")


if __name__ == "__main__":
    main()
