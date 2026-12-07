# nixi

Módulos de NixOS para red, registros y servicios de un NAS. El flake incluye un host de demostración que se puede evaluar con dependencias públicas.

## Máquinas

- [Hoth](hosts/hoth/) sirve de proxy público para Konae, Immich y otros servicios.
- [Scarif](hosts/scarif/) aloja el NAS, los servicios de fotos y documentos y la monitorización.
- [Mac](hosts/mac/) gestiona el entorno personal con nix-darwin y Home Manager.

## Qué contiene el flake

| Salida | Uso |
| --- | --- |
| `nixosModules.caddy-proxy` | Proxy inverso con certificados ACME mediante Cloudflare. |
| `nixosModules.check-disks` | Comando para consultar el estado de los discos. |
| `nixosModules.wireguard-server` | Servidor WireGuard con NAT. |
| `nixosModules.wireguard-client` | Cliente WireGuard para conectar dos hosts. |
| `nixosModules.journal-retention` | Retención de hasta 14 días y presupuesto de 1 GiB para el journal. |
| `nixosModules.nfs` | Exportaciones NFS con una ruta y una red declaradas por el host. |
| `nixosModules.openfan` | Control de ventiladores y métricas para OpenFan. |
| `nixosModules.tasmota-exporter` | Métricas de Prometheus para dispositivos Tasmota. |
| `nixosModules.usb-automount` | Montaje automático de unidades USB. |
| `nixosConfigurations.demo` | Configuración de ejemplo para evaluar el flake. |

Con flakes habilitados, ejecuta `nix flake check --no-build` desde un clon del repo. Nix evalúa el host de demostración sin activar ningún servicio.

## Cómo encaja Agenix

El repo privado `nixi-private` contiene las configuraciones de Hoth, Scarif y el Mac, Terraform y los archivos `.age` con sus reglas de destinatarios. Su flake fija una revisión de `nixi` e importa los módulos que usa cada host. Para reutilizar un módulo en otra instalación basta con importar la salida correspondiente de `nixosModules`.

En la configuración de despliegue, importa el módulo de Agenix y asigna un archivo `.age` a `age.secrets.<nombre>.file`. Agenix descifra el archivo al activar NixOS con una identidad autorizada. El servicio recibe la ruta de ejecución `config.age.secrets.<nombre>.path`.

Por ejemplo, Caddy recibe esa ruta en `services.caddy-proxy.cloudflareApiTokenFile`. Usa el mismo patrón para `privateKeyFile` de WireGuard. Consulta la [documentación de Agenix](https://github.com/ryantm/agenix) para configurar los destinatarios.

## Cambios a este repo

Usa dominios de ejemplo, valores ficticios y rutas de ejecución en el código público. Guarda en `nixi-private` las claves públicas junto a los nombres de máquina y los datos de red cuando formen parte del inventario de despliegue. Mantén fuera de Git las credenciales en claro, las claves privadas y el estado de Terraform.
