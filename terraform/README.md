# Provision hoth on Hetzner Cloud

Terraform creates the VM, its deploy SSH key entry and `hoth-network.json` with the public IPv4. It does not generate hoth's SSH host key: that key is `secrets/hostkeys/hoth_ed25519.age`, so a rebuilt hoth keeps the identity that its agenix secrets are encrypted to.

The state and `terraform.tfvars` (with the Hetzner token) are encrypted in `secrets/terraform/`. Run Terraform through the wrapper, which decrypts them into a temporary directory and encrypts the state back:

```bash
just tf plan
just tf apply
```

Commit and push `secrets/` when the wrapper reports that the state changed.

## Rebuild hoth

1. `just tf apply` creates an Ubuntu VM with the key in `hosts/hoth/deploy_key.pub` authorized for root.
2. `just install-hoth` runs nixos-anywhere with the host key from `secrets/hostkeys`. It needs Nix on the machine that runs it.
3. `just ssh hoth` should then connect as `luke` on port 69 over Tailscale and match `hosts/hoth/known_hosts`.

The deploy key is `~/.ssh/hoth_deploy_ed25519`. To rotate it, authorize the new public key in `hosts/hoth/deploy_key.pub`, deploy, and test a fresh login before removing the old key.

## When Tailscale is down

SSH on hoth listens on Tailscale and on WireGuard. From the home LAN, `just ssh hoth-wg` jumps through scarif to `10.200.200.1`. If that fails too, open hoth's web console in Hetzner Cloud and sign in as `luke`. `hoth_console_password.age` holds only the password's hash, so keep the password itself in your password manager. At the GRUB menu you can also boot an older configuration, and Hetzner's rescue system mounts the disk when nothing boots.
