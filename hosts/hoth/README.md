# Hoth

Hoth es el servidor público. Usa Caddy para servir Konae, el proxy de Immich y otros servicios. WireGuard conecta el proxy con el NAS y journald conserva los registros del sistema.

El perfil importa `nixosModules.caddy-proxy`, `nixosModules.wireguard-server` y `nixosModules.journal-retention`. La configuración de despliegue está en [nixi-private](https://github.com/danibram/nixi-private/tree/main/hosts/hoth).
