# nixi

Módulos de NixOS para Caddy, WireGuard y la retención del journal de systemd. El flake incluye un host de demostración que se puede evaluar con dependencias públicas.

## Qué contiene el flake

| Salida | Uso |
| --- | --- |
| `nixosModules.caddy-proxy` | Proxy inverso con certificados ACME mediante Cloudflare. |
| `nixosModules.wireguard-server` | Servidor WireGuard con NAT. |
| `nixosModules.wireguard-client` | Cliente WireGuard para conectar dos hosts. |
| `nixosModules.journal-retention` | Retención de hasta 14 días y presupuesto de 1 GiB para el journal. |
| `nixosConfigurations.demo` | Configuración de ejemplo para evaluar el flake. |

Con flakes habilitados, ejecuta `nix flake check --no-build` desde un clon del repo. Nix evalúa el host de demostración sin activar ningún servicio.

## Cómo encaja Agenix

El repo privado `nixi-private` está reservado para las configuraciones de despliegue, los archivos `.age` y sus reglas de destinatarios. Los despliegues importan los módulos de este repo y declaran sus secretos en la configuración privada.

En la configuración de despliegue, importa el módulo de Agenix y asigna un archivo `.age` a `age.secrets.<nombre>.file`. Agenix descifra el archivo al activar NixOS con una identidad autorizada. El servicio recibe la ruta de ejecución `config.age.secrets.<nombre>.path`.

Por ejemplo, Caddy recibe esa ruta en `services.caddy-proxy.cloudflareApiTokenFile`. Usa el mismo patrón para `privateKeyFile` de WireGuard. Consulta la [documentación de Agenix](https://github.com/ryantm/agenix) para configurar los destinatarios.

## Cambios a este repo

Usa dominios de ejemplo, valores ficticios y rutas de ejecución en el código público. Guarda en `nixi-private` las claves públicas junto a los nombres de máquina y los datos de red cuando formen parte del inventario de despliegue. Mantén fuera de Git las credenciales en claro, las claves privadas y el estado de Terraform.
