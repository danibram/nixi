# Provision Hoth on Hetzner Cloud

Hoth's deploy key lives at `~/.ssh/hoth_deploy_ed25519`. Terraform uses
[`hosts/hoth/deploy_key.pub`](../hosts/hoth/deploy_key.pub) to authorize SSH
during installation. NixOS authorizes the same public key for `luke`.

## Use the existing Terraform state

This repository contains the Terraform configuration. The existing local state, input values, and generated private SSH keys live outside Git. Keep using the checkout that owns that local state for Terraform until you move the state to a private backend or to the new checkout.

Verify that `terraform state list` shows the existing Hoth resources before running `plan` or `apply` from a new checkout. An empty state would plan to create another server.

## Provision a new Hoth

From the repository root, copy `terraform/terraform.tfvars.example` to
`terraform/terraform.tfvars` and set your Hetzner Cloud API token.

```bash
just terraform-init
just setup-hoth
```

`just setup-hoth` creates the Ubuntu VM, re-encrypts the agenix secrets and
runs nixos-anywhere. The installer uses the deploy key for temporary SSH
access on port 22. It copies Hoth's Terraform-generated host key into the
NixOS installation for SSH server authentication and agenix decryption.

## Deploy and inspect NixOS

```bash
just deploy-hoth
just ssh-hoth sudo -n systemctl --failed
```

Both commands connect as `luke` on port 69 over Tailscale and verify the host key against
[`ssh-hoth/known_hosts`](ssh-hoth/known_hosts). Terraform generates that pin
and `hoth_pubkey.nix` from the same host key. NixOS builds on Hoth and
activates with passwordless `sudo`.

If Tailscale is unavailable, open Hoth's web console in Hetzner Cloud and sign in
as `luke` with the console password. Run `sudo systemctl restart tailscaled` to
restart Tailscale. NixOS reads the console password hash from
`secrets/hoth_console_password.age`.

To rotate the deploy key on an existing Hoth, authorize the new public key
over an existing verified connection and test a fresh login before removing
the old key. Update `hosts/hoth/deploy_key.pub` and deploy the NixOS
configuration. Terraform's bootstrap settings apply when it creates a VM.
