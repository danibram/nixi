# Working on nixi

Read the [README](README.md) first. These rules apply to people and agents alike.

## Secrets

- This repo is public. `./secrets` is a clone of the private nixi-private repo and Git ignores it here. Never copy a decrypted value into this repo, a commit message, an issue or a tool's output.
- Check a secret's recipients in `secrets/secrets.nix` before adding or re-encrypting it. Decrypt with `age -d -i ~/.ssh/scarif_ed25519`; that `deployer` key can read every file.
- Before replacing an `.age` file, decrypt the new one and compare its sha256 with the plaintext. `agenix -e` with a scripted `EDITOR` once saved an empty secret.
- Commit `secrets/` before `just lock`, and push nixi-private before pushing a `flake.lock` that points at a new commit of it.

## Changing a host

- The Mac has no Nix. `just diff`, `deploy`, `trial` and `confirm` copy the tracked files of this checkout and of `./secrets` to the host and build there, so a new file must be `git add`ed before it exists for a build.
- Run `just diff <host>` first. Every package and `/etc` change in its output needs an explanation before you activate.
- Use `just trial <host>` for changes to the firewall, SSH, Tailscale or WireGuard: open a new SSH session, check the services, then `just confirm <host>`. Without the confirm, the host returns to its boot default after 5 minutes.
- After activating, read the result back on the host: `systemctl --failed`, the service you changed, and for public sites `https://app.konae.es/_konae/health` and `https://photos.dbr.io`.
- Konae's image is pinned by tag and digest in `hosts/hoth/konae.nix`. Changing it restarts only `podman-konae`.
- Immich comes from `nixpkgs-unstable`. Updating that input can upgrade Immich and migrate its database, so pin it on purpose and check the Immich version in `just diff scarif`.

## scarif's cold storage

- The `tank` pool stays exported so its four disks can sleep. `backup-to-tank` imports it on Sundays at 04:00 and the monthly scrub on the first Sunday.
- Do not run `zpool import` (even without arguments), `smartctl`, `lsblk` or anything else that reads those disks. Check their power state with `sudo hdparm -C /dev/sd[a-d]`, which does not wake them.
- A deploy that restarts udev or ZED can spin the disks up briefly. Say so before deploying.

## Machines and access

- `just ssh hoth` connects as `luke` over Tailscale. `just ssh hoth-wg` reaches hoth over WireGuard through scarif's LAN address, for when Tailscale is down. `just ssh scarif` uses the LAN and `just ssh scarif2` Tailscale, as `scarif-deploy`. All use port 69 and the host keys in `hosts/<host>/known_hosts`.
- hoth only accepts 80 and 443 from Cloudflare, SSH over Tailscale and WireGuard, and Caddy metrics only over WireGuard. If neither path works, use the Hetzner web console (see `terraform/README.md`).
- scarif opens SSH, Samba, NFS and HTTPS on its LAN interface. Clients reach Immich at `https://photos.local.dbr.io`, which Tailscale routes from outside home. Over WireGuard, hoth reaches only Immich (2283) and the copyparty gateway (3924).
- On both hosts, tailnet-ingress filters local input before ts-input. It reads allowedTCPPorts and allowedUDPPorts from `networking.firewall.interfaces.tailscale0`. Port ranges and forwarded traffic are outside this rule. Use a trial for changes and check both SSH paths.
