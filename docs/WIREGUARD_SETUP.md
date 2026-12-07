# WireGuard entre hoth y scarif

El túnel `wg0` conecta hoth (`10.200.200.1`, UDP `51820`) con scarif
(`10.200.200.2`). El proxy de Immich usa ese enlace para acceder al puerto
`2283` de scarif.

Las direcciones del enlace y el puerto de la pasarela de Copyparty viven en
`hosts/network.nix`. Terraform escribe la IPv4 pública de Hoth en
`terraform/hoth-network.json` durante el apply. Incluye ese archivo en Git
cuando cambie la dirección y vuelve a evaluar Scarif antes de activarlo.

## Rotar los dos pares

Desde la raíz del repo, genera cada privada y pásala por stdin a `age`. El
archivo de destinatarios sale de `secrets/secrets.nix`, que también usa agenix
para recifrar los secretos.

```bash
set -euo pipefail
umask 077
work=$(mktemp -d)
trap 'rm -r "$work"' EXIT

for secret in wireguard_server_private_key.age wireguard_scarif_private_key.age; do
  nix eval --impure --json --expr "(import ./secrets/secrets.nix).\"$secret\".publicKeys" |
    jq -r '.[]' > "$work/recipients"
  wg genkey | age -a -R "$work/recipients" -o "$work/$secret"
  age -d -i ~/.ssh/scarif_ed25519 "$work/$secret" |
    wg pubkey > "$work/$secret.pub"
done

cp "$work/"*.age secrets/
cat "$work/"*.pub
```

Pon la pública de scarif en `services.wireguard-server.peers` de
`hosts/hoth/default.nix` y la de hoth en
`services.wireguard-client.peerPublicKey` de `hosts/scarif/default.nix`.

Compila las dos configuraciones antes de activar ninguna. Comprueba el acceso
SSH a ambos hosts fuera del túnel y conserva las generaciones anteriores para
poder volver a ellas. Coordina la activación para que las dos puntas cambien en
la misma ventana. Si una punta conserva la clave anterior en memoria tras
activar agenix, recarga la privada de `wg0` desde el archivo de agenix
correspondiente.

En ambos hosts, `sudo wg show wg0` debe mostrar las públicas nuevas y un
handshake reciente. Desde hoth, comprueba el paso a Immich con
`curl -fsS http://10.200.200.2:2283/api/server/ping`.

## Peer de Transmission

Transmission y su namespace están desactivados. Para reactivarlos, genera un
par propio para el namespace y declara un secreto agenix para su configuración.
Usa la pública vigente de hoth y asigna `10.200.200.3/32` al nuevo peer en
`hosts/hoth/default.nix`. En scarif, configura `services.wireguard-netns` con
`privateIP = "10.200.200.3/24"` y `configFile` apuntando al secreto de agenix.
Activa el namespace `wg_client` y Transmission en `hosts/scarif/podman.nix`.

## Troubleshooting

### El túnel no se conecta

1. Verifica que el puerto UDP 51820 esté abierto en el firewall de hoth
2. Verifica que la IP pública de hoth sea correcta en el config del cliente
3. Verifica las claves públicas/privadas

### Transmission no puede conectarse a internet

1. Verifica que el namespace esté activo: `sudo systemctl status wg_client`
2. Verifica conectividad desde el namespace: `sudo ip netns exec wg_client ping 1.1.1.1`
3. Verifica NAT en hoth: `sudo iptables -t nat -L -n -v`

### El WebUI de Transmission no es accesible

El proxy socket debería estar corriendo. Verifica:

```bash
sudo systemctl status transmission-proxy
sudo systemctl status transmission-proxy.socket
```

## Troubleshoot
Plan de verificación capa a capa — cuando algo falle, recorres de abajo a arriba hasta encontrar dónde se rompe:

  1. Túnel WG levantado
  # en hoth
  sudo wg show          # handshake reciente con scarif
  ping -c2 10.200.200.2 # mgmt peer
  ping -c2 10.200.200.3 # si Transmission está habilitado

  # en scarif (host)
  sudo wg show
  ping -c2 10.200.200.1

  # en scarif (si Transmission está habilitado)
  sudo ip netns exec wg_client wg show
  sudo ip netns exec wg_client ping -c2 10.200.200.1
  Si "latest handshake" no aparece: clave mal, endpoint incorrecto, o UDP 51820 bloqueado en algún firewall (mirar networking.firewall.allowedUDPPorts en hoth y, si tu router lo hace, NAT saliente en casa).

  2. Immich alcanzable por el túnel (camino entrada)
  # en hoth
  curl -sI http://10.200.200.2:2283/api/server/ping
  Si conecta pero 403/404: bien, llegas; si "connection refused": Immich no escucha en esa IP (revisar host = "0.0.0.0" en modules/services/immich/default.nix:46). Si "connection timed out": firewall en
  scarif — abrir 2283 en wg0 (networking.firewall.interfaces.wg0.allowedTCPPorts = [ 2283 ]).

  3. Proxy corriendo en hoth
  sudo systemctl status podman-immich-public-proxy
  curl -sI http://127.0.0.1:3000/
  sudo podman logs --tail 50 immich-public-proxy
  Los logs del proxy te dicen explícitamente si no puede llegar a IMMICH_URL (timeouts → vuelves a la capa 2).

  4. Caddy + certificado
  sudo systemctl status caddy acme-dbr.io
  sudo journalctl -u caddy -f                    # en otra terminal
  # desde tu portátil:
  curl -sv https://photos.dbr.io/ | head
  openssl s_client -connect photos.dbr.io:443 -servername photos.dbr.io </dev/null 2>/dev/null \
    | openssl x509 -noout -issuer -dates         # issuer = Let's Encrypt, no expirado
  Si el cert no sale: journalctl -u acme-dbr.io — el DNS-01 falla si el token de Cloudflare no tiene permiso Zone:DNS:Edit sobre dbr.io.

  5. DNS público
  dig +short photos.dbr.io
  # debe devolver la IPv4 de hoth (terraform output server_ipv4)

  6. End-to-end de verdad
  - En Immich (desde casa): crear un álbum, compartirlo, copiar el link /share/<key>.
  - En el móvil con 4G/datos (importante, no por wifi de casa): abrir https://photos.dbr.io/share/<key>. Si cargan miniaturas → el proxy hace hop completo de bytes hoth → scarif → de vuelta.

  7. Salida de Transmission (camino contrario)
  # IP saliente desde el netns DEBE ser la pública de hoth
  sudo ip netns exec wg_client curl -s ifconfig.me
  # IP saliente fuera del netns es la tuya doméstica
  curl -s ifconfig.me
  Si son la misma → el netns no está saliendo por hoth, mirar la default route dentro del netns. En la WebUI de Transmission, añadir un tracker tipo http://ipv4.icanhazip.com o usar checkmyip en algún cliente
   de torrent — IP reportada = IP de hoth.

  Monitorización continua (la parte de mantenimiento simple)
  - Ya tienes Prometheus en scarif. Añade un blackbox_exporter haciendo probe HTTPS a https://photos.dbr.io/healthz cada minuto y un alert si falla > 5 min.
  - Aprovecha tu telegram-notify (modules/common/telegram-notify.nix) para alertar si:
    - wg show no muestra handshake en los últimos 3 min.
    - El acme-dbr.io.service falla un renew.
  - Métrica clave que conviene exportar: el "latest handshake" de cada peer (existe prometheus-wireguard-exporter). Con eso ves si el túnel se cae aunque la app siga sirviendo desde caché.

  Resumen del orden mental cuando algo se rompe: DNS → cert → Caddy → proxy → WG → Immich. El 80% de los fallos serán capa 1 (handshake) o capa 4 (cert/CF token).


 ssh -p 69 luke@hoth 'sudo systemctl reset-failed podman-immich-public-proxy podman-scrapy-bot && sudo systemctl restart podman-immich-public-proxy podman-scrapy-bot'