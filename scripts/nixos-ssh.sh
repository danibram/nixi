#!/usr/bin/env bash
# Open an SSH session to a host with its pinned host key and deploy key,
# independent of ~/.ssh/config.
#
#   scripts/nixos-ssh.sh <hoth|hoth-wg|scarif|scarif2> [command...]
#
# hoth-wg reaches hoth over WireGuard through scarif's LAN address, for when
# Tailscale is down.
set -euo pipefail

profile=${1:?host}
shift
root=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)

jump=
case "$profile" in
  hoth)
    host=hoth
    address=hoth.tail68e555.ts.net
    user=luke
    ;;
  hoth-wg)
    host=hoth
    address=10.200.200.1
    user=luke
    jump=scarif-jump
    ;;
  scarif|scarif2)
    host=scarif
    # scarif is the LAN address, scarif2 the Tailscale one.
    address=10.0.0.2
    if [[ "$profile" == scarif2 ]]; then
      address=100.109.74.44
    fi
    user=scarif-deploy
    ;;
  *)
    echo "Unknown SSH target: $profile" >&2
    exit 2
    ;;
esac

ssh_dir=$(mktemp -d /tmp/nixi-ssh.XXXXXXXX)
trap 'rm -rf "$ssh_dir"' EXIT

cat > "$ssh_dir/config" <<EOF
Host scarif-jump
  HostName 10.0.0.2
  User scarif-deploy
  HostKeyAlias scarif
  IdentityFile ~/.ssh/scarif_deploy_ed25519

Host *
  Port 69
  HostKeyAlias $host
  IdentityFile ~/.ssh/${host}_deploy_ed25519
  IdentitiesOnly yes
  BatchMode yes
  StrictHostKeyChecking yes
  UserKnownHostsFile $ssh_dir/known_hosts
  GlobalKnownHostsFile none
  UpdateHostKeys no
  ServerAliveInterval 15
EOF

cat "$root/hosts/hoth/known_hosts" "$root/hosts/scarif/known_hosts" > "$ssh_dir/known_hosts"
ssh -F "$ssh_dir/config" ${jump:+-J "$jump"} "$user@$address" "$@"
