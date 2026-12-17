Imagen de BIND 9.18 usada por `dns-primary` y `dns-secondary` (variable `BIND_ROLE`).
La configuración se monta desde `dns-primary/` o `dns-secondary/` en `/etc/bind/src`;
el entrypoint la copia, genera la llave TSIG (primario) y valida con `named-checkconf`.
Ver el README principal.
