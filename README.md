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

## Network access

Both hosts load `tailnet-ingress` before Tailscale. The nftables input chain reads the TCP and UDP port lists on the Tailscale interface. Hoth accepts SSH. Scarif also accepts web and Samba traffic. The chain leaves forwarded subnet traffic to Tailscale policy. Caddy limits the thermostat site to LAN and Tailscale addresses. These rules do not distinguish individual tailnet devices.

Scarif exports `/mnt/media` to one LAN IPv4 address. Reserve that address for the client in DHCP. If the address changes, update `services.nfs-server.allowedNetwork` and check `sudo exportfs -s` during the trial.

## Weekly backups on scarif

Every Sunday at 04:00 local time, `backup-to-tank` waits for the monthly scrub if necessary. It checks the mounted pool before writing. Leave the pool exported outside scheduled maintenance.

- Immich checks the source volume, library markers, media and a PostgreSQL dump less than 36 hours old. A dry run aborts if rsync would delete more than 1,000 entries. The job takes a ZFS snapshot before syncing and keeps the last eight matching snapshots after a successful sync. If the mirror fails, inspect the source and the latest snapshot before retrying.
- Vaultwarden stops for the local copy. The job checks SQLite and reads the encrypted archive before publishing it.
- Caleon, private Konae and copyparty each keep eight verified encrypted archives. The job restores every file into a temporary directory, compares hashes and checks SQLite. Copyparty covers `shares.db`. The files under `/mnt/media` need a separate backup.

For recovery, decrypt the selected archive with age and the recovery identity into an empty private directory. Check the restored database before replacing application data. Keep Caleon's credentials key with its database. Use the Konae copy and revocations together.

Check `systemctl list-timers 'backup-to-tank*' 'tank-backup-age*' 'zfs-scrub-tank*'` and `journalctl -u backup-to-tank`. The daily check uses the last successful run, or the installation date until the first success. Telegram reports failed jobs and gaps over eight days. Run the tests with `python3 -B -m unittest discover -s modules/cold-backup` and age and ssh-keygen on PATH.

## Caleon on scarif

The Sunday 04:00 `backup-to-tank` job saves an online SQLite snapshot, local settings, the credentials key when present and the thermostat's JSON backups. It writes encrypted archives to `/mnt/tank/caleon` while the pool is already mounted. Both the host key and the recovery key used for Vaultwarden can decrypt them. Before publishing each archive, the job decrypts it, compares every file and checks SQLite integrity. It retains eight successful copies.

To rehearse recovery, use a copy of an archive obtained during a scheduled maintenance window. Set `ARCHIVE` and `IDENTITY` to absolute paths outside the checkout. Work in a private directory on encrypted storage.

```sh
umask 077
restore=$(mktemp -d)
age -d -i "$IDENTITY" -o "$restore/caleon.tar.gz" "$ARCHIVE" &&
  tar -xzf "$restore/caleon.tar.gz" -C "$restore" &&
  sqlite3 -readonly "$restore/history.sqlite" 'PRAGMA integrity_check'
```

Expect `ok`. Keep the matching `secrets.key` with the database. A live recovery requires stopping `podman-caleon`, preserving the previous data directory including WAL files, and restoring into an empty directory with the original permissions. Remove the temporary plaintext after verification.

On Mondays from 09:00 local time, `caleon-monitor` sends the previous week's summary through `notify`. It retries unconfirmed deliveries on the next timer tick that Monday. The marker in `/var/lib/caleon-monitor/week` records the start date of the last confirmed week.

Run `python3 -B -m unittest discover -s modules/services/caleon` to test alerts and reports against a temporary database and a fake notifier.
