# nixi

NixOS and nix-darwin configuration for three machines:

| Host | What it does | Flake output |
| --- | --- | --- |
| hoth | Hetzner VPS. Caddy serves Konae, the Immich and copyparty share proxies and other sites behind Cloudflare. WireGuard server for scarif. | `nixosConfigurations.hoth` |
| scarif | Home NAS. Private Konae, Immich, Vaultwarden, copyparty, Samba, NFS, Grafana and Prometheus, plus the cold-storage pool `tank`. | `nixosConfigurations.scarif` |
| mac | nix-darwin and Home Manager for the laptop. | `darwinConfigurations.mac` |

## Layout

- `hosts/<host>/` holds each machine's configuration. `hosts/network.nix` has the addresses and interfaces that more than one host needs.
- `modules/` holds the NixOS modules. The top-level ones (`caddy.nix`, `nfs.nix`, `wireguard-*.nix`, `openfan`, `tasmota-exporter`, `usb-automount`, `check-disks`) take their settings as options; `modules/common` and `modules/services` are this setup's shared pieces.
- `users/` holds the Home Manager profiles: `dbr` on the Mac, `luke` on hoth.
- `terraform/` creates the hoth VM on Hetzner Cloud.
- `scripts/` and the `Justfile` deploy, lock and run Terraform.

## Secrets

Secrets live in the private repo [nixi-private](https://github.com/danibram/nixi-private), which this flake reads as its `secrets` input. It holds only encrypted files:

- the agenix secrets and `secrets.nix` with their recipients,
- hoth's SSH host key, which is also hoth's agenix identity,
- the Terraform state and variables.

A host declares a secret with `age.secrets.<name>.file = "${inputs.secrets}/<name>.age"` and passes `config.age.secrets.<name>.path` to the service, so the plaintext only exists under `/run/agenix` on the machine.

## Deploy

The machine you deploy from needs `git`, `just`, `age` and SSH access, but not Nix: the scripts copy the checkout to the target and build there.

```bash
git clone git@github.com:danibram/nixi.git && cd nixi
git clone git@github.com:danibram/nixi-private.git secrets

just diff hoth        # build on hoth and list what changes
just deploy hoth      # build, make it the boot default and activate
just trial scarif2    # activate, and roll back after 5 minutes...
just confirm scarif2  # ...unless you confirm
```

`scarif` connects over the LAN and `scarif2` over Tailscale. Use `trial` for changes that can cut SSH, such as the firewall, Tailscale or WireGuard.

After changing `secrets/`, commit and push it, then run `just lock` so `flake.lock` points at that commit. `just lock --update-input nixpkgs` updates other inputs the same way, on scarif.

`just tf plan` and `just tf apply` run Terraform with the decrypted state in a temporary directory and encrypt it back into `secrets/`. See [terraform/README.md](terraform/README.md) to rebuild hoth.

## Konae installations

| Host | Editor and owner MCP | App addresses | Access |
| --- | --- | --- | --- |
| hoth | `https://app.konae.es` | `*.konae.app` | Cloudflare |
| scarif | `https://app.local.konae.es` | `*.local.konae.app` | LAN and Tailscale |

Each host pins its image in `hosts/<host>/konae.nix` and keeps its accounts, data and installation keys separate. Both use the Podman module and Caddy proxy in `modules/services/konae/`. The proxy requires either `"public"` or a nonempty list of source networks. On Scarif, Caddy checks the peer address for the editor, app domain and wildcard. The Kernel listens only on loopback.

Point the DNS-only A records for `app.local.konae.es`, `local.konae.app` and `*.local.konae.app` at Scarif's LAN address, `10.0.0.2`. Tailscale clients need the advertised LAN route. These CNAME records let Scarif renew both certificates with its existing DNS credentials.

| ACME challenge | CNAME target |
| --- | --- |
| `_acme-challenge.local.konae.es` | `_acme-challenge.konae-es.local.dbr.io` |
| `_acme-challenge.local.konae.app` | `_acme-challenge.konae.local.dbr.io` |

After a switch, check `https://app.local.konae.es/_konae/health` from the LAN and Tailscale. Check the image digest with `just ssh scarif 'sudo podman inspect konae --format "{{.ImageDigest}}"`. The existing `konae-monitor` on Scarif checks Hoth. Scarif writes mail to its local mailbox and keeps hourly copies on the same host.

## Disk space on hoth

Every 15 minutes, `hoth-disk-space` checks free space on `/`. Telegram reports changes between normal, warning below 8 GiB and error below 4 GiB. If delivery fails, the next check retries.

Every Monday, `podman-prune` checks the Konae and Immich proxy images. It keeps images in use, the newest older build per service and all builds from the last seven days. It only removes older untagged images. If no container references a service's images, it skips that service. The job leaves volumes, backups and recovery directories alone.
