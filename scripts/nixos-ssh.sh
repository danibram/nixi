#!/usr/bin/env bash
# Open an SSH session to a host with its pinned host key and deploy key,
# independent of ~/.ssh/config.
#
#   scripts/nixos-ssh.sh <hoth|scarif|scarif2> [command...]
set -euo pipefail

profile=${1:?host}
shift
root=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)

case "$profile" in
  hoth)
    host=hoth
    address=hoth.tail68e555.ts.net
    user=luke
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

cp "$root/hosts/$host/known_hosts" "$ssh_dir/known_hosts"
ssh -F "$ssh_dir/config" "$user@$address" "$@"
