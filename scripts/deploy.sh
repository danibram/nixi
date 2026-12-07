#!/usr/bin/env bash
# Build a NixOS host on the host itself and activate it.
#
#   scripts/deploy.sh <hoth|scarif|scarif2> <diff|switch|trial|confirm>
#
# The tracked files of this checkout and of the secrets/ clone are copied to
# the target, so the machine running this script needs neither Nix nor access
# to the private repo.
#
#   diff     build and list package changes against the running system
#   switch   build, make it the boot default and activate it
#   trial    activate without touching the boot default, and roll back to the
#            boot default after 5 minutes unless `confirm` runs first
#   confirm  cancel the pending rollback and switch to the same configuration
set -euo pipefail

profile=${1:?host}
action=${2:-diff}
host=${profile%2}
root=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
secrets="$root/secrets"

if [[ ! -d "$secrets/.git" ]]; then
  echo "Clone git@github.com:danibram/nixi-private.git into $secrets first." >&2
  exit 1
fi

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
(cd "$root" && git ls-files -z | COPYFILE_DISABLE=1 tar --no-xattrs --null -T - -cf "$stage/nixi.tar")
(cd "$secrets" && git ls-files -z | COPYFILE_DISABLE=1 tar --no-xattrs --null -T - -cf "$stage/secrets.tar")

IFS= read -r -d '' remote <<'REMOTE' || true
set -euo pipefail
export LC_ALL=C
host=$1 action=$2
work=$(mktemp -d /tmp/nixi-deploy.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
tar -xf - -C "$work"
mkdir "$work/nixi" "$work/secrets"
tar -xf "$work/nixi.tar" -C "$work/nixi"
tar -xf "$work/secrets.tar" -C "$work/secrets"

system=$(nix build --no-link --print-out-paths --no-write-lock-file \
  --override-input secrets "path:$work/secrets" \
  "path:$work/nixi#nixosConfigurations.$host.config.system.build.toplevel")
echo "Built $system"

# The activation runs as its own unit, so it finishes even if this SSH session
# drops when sshd, tailscaled or the firewall restart.
activate() {
  local unit="nixi-activate-$(date +%s)" status=0
  sudo -n systemd-run --quiet --collect --wait --unit "$unit" \
    "$system/bin/switch-to-configuration" "$1" || status=$?
  sudo -n journalctl --quiet --no-pager -o cat -u "$unit"
  return "$status"
}

case "$action" in
  diff)
    nix store diff-closures /run/current-system "$system"
    echo "Changed files under /etc:"
    diff -rq /run/current-system/etc "$system/etc" 2>/dev/null |
      sed -E "s#^Files /run/current-system/etc/([^ ]+) and .*#  \1#; s#^Only in /run/current-system/etc/?([^:]*): (.*)#  removed \1/\2#; s#^Only in $system/etc/?([^:]*): (.*)#  added \1/\2#" || true
    ;;
  switch|confirm)
    if [[ "$action" == confirm ]]; then
      sudo -n systemctl stop nixi-rollback.timer 2>/dev/null || true
    fi
    sudo -n nix-env -p /nix/var/nix/profiles/system --set "$system"
    activate switch
    ;;
  trial)
    sudo -n systemd-run --quiet --collect --unit nixi-rollback --on-active=5min \
      /nix/var/nix/profiles/system/bin/switch-to-configuration test
    echo "Rollback to the boot default is scheduled in 5 minutes."
    activate test
    ;;
  *)
    echo "Unknown action: $action" >&2
    exit 2
    ;;
esac
echo "Running: $(readlink /run/current-system)"
REMOTE

tar -C "$stage" -cf - nixi.tar secrets.tar |
  bash "$root/scripts/nixos-ssh.sh" "$profile" ssh \
    "bash -c $(printf '%q' "$remote") deploy $(printf '%q' "$host") $(printf '%q' "$action")"
