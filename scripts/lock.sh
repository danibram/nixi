#!/usr/bin/env bash
# Refresh flake.lock on scarif, so the machine running this needs no Nix.
# The secrets input is locked to the commit checked out in secrets/.
#
#   scripts/lock.sh                       relock secrets only
#   scripts/lock.sh --update-input nixpkgs   any extra `nix flake lock` flags
set -euo pipefail

root=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
secrets="$root/secrets"
remote_url=ssh://git@github.com/danibram/nixi-private.git

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
(cd "$root" && git ls-files -z | COPYFILE_DISABLE=1 tar --no-xattrs --null -T - -cf "$stage/nixi.tar")
git -C "$secrets" bundle create "$stage/secrets.bundle" HEAD 2>/dev/null

IFS= read -r -d '' remote <<'REMOTE' || true
set -euo pipefail
work=$(mktemp -d /tmp/nixi-lock.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
tar -xf - -C "$work"
mkdir "$work/nixi"
tar -xf "$work/nixi.tar" -C "$work/nixi"
nix shell nixpkgs#git --command git clone --quiet "$work/secrets.bundle" "$work/secrets" >&2
nix flake lock "path:$work/nixi" \
  --override-input secrets "git+file://$work/secrets" "$@" >&2
cat "$work/nixi/flake.lock"
REMOTE

args=""
for arg in "$@"; do args+=" $(printf '%q' "$arg")"; done

tar -C "$stage" -cf - nixi.tar secrets.bundle |
  bash "$root/scripts/nixos-ssh.sh" scarif2 ssh "bash -c $(printf '%q' "$remote") lock$args" > "$stage/flake.lock"

jq --arg url "$remote_url" '
  .nodes.secrets.locked.url = $url
  | .nodes.secrets.locked.ref = "main"
  | .nodes.secrets.original = { type: "git", url: $url }
' "$stage/flake.lock" > "$root/flake.lock"
jq -r '.nodes.secrets.locked.rev' "$root/flake.lock"
