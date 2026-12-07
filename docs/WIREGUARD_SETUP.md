# WireGuard between hoth and scarif

The `wg0` tunnel connects hoth (`10.200.200.1`, UDP `51820`) with scarif
(`10.200.200.2`). The Immich proxy uses that link to reach port `2283` on
scarif.

The link addresses and the Copyparty gateway port live in
`hosts/network.nix`. Terraform writes Hoth's public IPv4 to
`terraform/hoth-network.json` during the apply. Commit that file when the
address changes and evaluate Scarif again before activating it.

## Rotate both key pairs

From the repo root, generate each private key and pipe it to `age`. The
recipients come from `secrets/secrets.nix` in the nixi-private clone, which
agenix also uses to re-encrypt the secrets.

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

Commit and push the new files in `secrets/`, then run `just lock` so
`flake.lock` points at that commit.

Put scarif's public key in `services.wireguard-server.peers` in
`hosts/hoth/vpn.nix` and hoth's in `services.wireguard-client.peerPublicKey`
in `hosts/scarif/default.nix`.

Build both configurations (`just diff hoth`, `just diff scarif`) before
activating either. Check SSH access to both hosts outside the tunnel and keep
the previous generations so you can go back to them. Activate both ends in the
same window. If one end keeps the old key in memory after agenix runs, reload
the `wg0` private key from the matching agenix file.

On both hosts, `sudo wg show wg0` must show the new public keys and a recent
handshake. From hoth, check the path to Immich with
`curl -fsS http://10.200.200.2:2283/api/server/ping`.

## Transmission peer

Transmission and its namespace are off. To turn them back on, generate a
separate key pair for the namespace and declare an agenix secret for its
configuration. Use hoth's current public key and assign `10.200.200.3/32` to
the new peer in `hosts/hoth/vpn.nix`. On scarif, configure
`services.wireguard-netns` with `privateIP = "10.200.200.3/24"` and
`configFile` pointing at the agenix secret. Turn on the `wg_client` namespace
and Transmission in `hosts/scarif/podman.nix`.

## Troubleshooting

### The tunnel does not connect

1. Check that UDP port 51820 is open in hoth's firewall
2. Check that hoth's public IP is right in the client config
3. Check the public and private keys

### Transmission cannot reach the internet

1. Check that the namespace is up: `sudo systemctl status wg_client`
2. Check connectivity from the namespace: `sudo ip netns exec wg_client ping 1.1.1.1`
3. Check NAT on hoth: `sudo iptables -t nat -L -n -v`

### The Transmission web UI is not reachable

The socket proxy should be running. Check:

```bash
sudo systemctl status transmission-proxy
sudo systemctl status transmission-proxy.socket
```

## Layer by layer

When something fails, walk these layers from the bottom up until you find
where it breaks.

1. WireGuard tunnel up

   ```bash
   # on hoth
   sudo wg show          # recent handshake with scarif
   ping -c2 10.200.200.2 # mgmt peer
   ping -c2 10.200.200.3 # if Transmission is on

   # on scarif (host)
   sudo wg show
   ping -c2 10.200.200.1

   # on scarif (if Transmission is on)
   sudo ip netns exec wg_client wg show
   sudo ip netns exec wg_client ping -c2 10.200.200.1
   ```

   If "latest handshake" does not appear, the key or the endpoint is wrong, or
   UDP 51820 is blocked by a firewall (check `networking.firewall.allowedUDPPorts`
   on hoth and, if your router does it, outbound NAT at home).

2. Immich reachable through the tunnel (inbound path)

   ```bash
   # on hoth
   curl -sI http://10.200.200.2:2283/api/server/ping
   ```

   A 403 or 404 means the request arrives. "Connection refused" means Immich
   does not listen on that IP (check `host = "0.0.0.0"` in
   `modules/services/immich/default.nix`). "Connection timed out" points at the
   firewall on scarif: open 2283 on wg0
   (`networking.firewall.interfaces.wg0.allowedTCPPorts = [ 2283 ]`).

3. Proxy running on hoth

   ```bash
   sudo systemctl status podman-immich-public-proxy
   curl -sI http://127.0.0.1:3000/
   sudo podman logs --tail 50 immich-public-proxy
   ```

   The proxy logs say when it cannot reach `IMMICH_URL` (timeouts send you back
   to layer 2).

4. Caddy and certificate

   ```bash
   sudo systemctl status caddy acme-dbr.io
   sudo journalctl -u caddy -f                    # in another terminal
   # from your laptop (through Cloudflare):
   curl -sv https://photos.dbr.io/ | head
   # on hoth (the origin certificate; from outside you see Cloudflare's edge certificate):
   openssl s_client -connect 127.0.0.1:443 -servername photos.dbr.io </dev/null 2>/dev/null \
     | openssl x509 -noout -issuer -dates         # issuer = Let's Encrypt, not expired
   ```

   If the certificate is not issued, read `journalctl -u acme-dbr.io`. DNS-01
   fails if the Cloudflare token lacks the Zone:DNS:Edit permission on dbr.io.

5. Public DNS

   ```bash
   dig +short photos.dbr.io
   # the record is proxied, so this returns Cloudflare addresses; the origin
   # behind it is hoth's IPv4 (the ipv4 field of terraform/hoth-network.json)
   ```

6. Real end to end

   - In Immich (from home): create an album, share it and copy the
     `/share/<key>` link.
   - On a phone over mobile data (not home Wi-Fi): open
     `https://photos.dbr.io/share/<key>`. If thumbnails load, the proxy carries
     the bytes all the way from hoth to scarif and back.

7. Transmission egress (the other direction)

   ```bash
   # outbound IP from the netns MUST be hoth's public IP
   sudo ip netns exec wg_client curl -s ifconfig.me
   # outbound IP outside the netns is your home IP
   curl -s ifconfig.me
   ```

   If both match, the netns is not going out through hoth; check the default
   route inside the netns. In the Transmission web UI, add a tracker such as
   `http://ipv4.icanhazip.com`, or use a check-my-IP torrent: the reported IP
   must be hoth's.

### Ongoing monitoring

- Prometheus already runs on scarif. Add a blackbox_exporter HTTPS probe for
  `https://photos.dbr.io/healthz` every minute and an alert if it fails for more
  than 5 minutes.
- Use telegram-notify (`modules/common/telegram-notify.nix`) to alert when:
  - `wg show` shows no handshake in the last 3 minutes.
  - `acme-dbr.io.service` fails a renewal.
- Export the "latest handshake" of each peer (prometheus-wireguard-exporter
  does this). It shows when the tunnel drops even if the app keeps serving
  from cache.

Order to check when something breaks: DNS, certificate, Caddy, proxy,
WireGuard, Immich. Most failures are in layer 1 (handshake) or layer 4
(certificate or Cloudflare token).

## Restart the public proxies on hoth

```bash
ssh -p 69 luke@hoth 'sudo systemctl reset-failed podman-immich-public-proxy podman-scrapy-bot && sudo systemctl restart podman-immich-public-proxy podman-scrapy-bot'
```
