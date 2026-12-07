# Deploys build on the target host, so this machine needs no Nix.
# Clone git@github.com:danibram/nixi-private.git into ./secrets first.

default:
  @just --list

# Build a host and list package changes against the running system (hoth, scarif or scarif2).
diff host:
  @bash scripts/deploy.sh {{host}} diff

# Build a host, make it the boot default and activate it.
deploy host:
  @bash scripts/deploy.sh {{host}} switch

# Activate a host without changing the boot default; it rolls back after 5 minutes.
trial host:
  @bash scripts/deploy.sh {{host}} trial

# Keep a trial: cancel the rollback and switch for good.
confirm host:
  @bash scripts/deploy.sh {{host}} confirm

# SSH into a host as its deploy user (scarif2 goes over Tailscale).
[positional-arguments]
ssh host *args:
  @bash scripts/nixos-ssh.sh "$@"

# Refresh flake.lock on scarif, e.g. `just lock --update-input nixpkgs`.
[positional-arguments]
lock *args:
  @bash scripts/lock.sh "$@"

# Run Terraform with the encrypted state, e.g. `just tf plan`.
[positional-arguments]
tf *args:
  @bash scripts/tf.sh "$@"

# Build and switch the Mac (needs Nix on the Mac).
switch-mac:
  sudo darwin-rebuild switch --flake .#mac --override-input secrets path:./secrets

# First nix-darwin activation, before darwin-rebuild is on PATH.
bootstrap-mac:
  sudo nix run --inputs-from . nix-darwin#darwin-rebuild -- switch --flake .#mac --override-input secrets path:./secrets

# The VM gets the existing host key, so agenix needs no rekey. Nix fetches
# the secrets input over SSH from GitHub.
# Install NixOS on a fresh hoth VM with nixos-anywhere (needs Nix on this machine).
install-hoth:
  #!/usr/bin/env bash
  set -euo pipefail
  ip=$(jq -r .ipv4 terraform/hoth-network.json)
  extra=$(mktemp -d)
  trap 'rm -rf "$extra"' EXIT
  install -d -m 755 "$extra/etc/ssh"
  age -d -i ~/.ssh/scarif_ed25519 -o "$extra/etc/ssh/ssh_host_ed25519_key" secrets/hostkeys/hoth_ed25519.age
  chmod 600 "$extra/etc/ssh/ssh_host_ed25519_key"
  cp hosts/hoth/ssh_host_ed25519_key.pub "$extra/etc/ssh/"
  nix run github:nix-community/nixos-anywhere -- \
    --build-on remote \
    --extra-files "$extra" \
    --flake .#hoth \
    -i ~/.ssh/hoth_deploy_ed25519 \
    "root@$ip"

# Re-encrypt every secret after a recipient in secrets/secrets.nix changes (needs Nix).
rekey:
  cd secrets && nix run github:ryantm/agenix -- -i ~/.ssh/scarif_ed25519 -r
