# Working on nixi

Read the [README](README.md) first. This repo is public; `./secrets` is a clone of the private repo and is ignored by Git here.

- Never print, diff or commit decrypted secrets. Check a secret's recipients in `secrets/secrets.nix` before adding or re-encrypting it.
- Check a change with `just diff <host>` before activating it. The output must explain every package and `/etc` change.
- Activate changes that touch the firewall, SSH, Tailscale or WireGuard with `just trial <host>`, open a new SSH session, then `just confirm <host>`.
- On scarif, do not run `zpool import`, `smartctl` or anything else that reads the `tank` disks. The pool stays exported so the disks can sleep.
- Commit `secrets/` before running `just lock`, and push `nixi-private` before pushing a `flake.lock` that points at a new commit of it.
