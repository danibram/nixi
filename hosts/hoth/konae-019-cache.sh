#!/usr/bin/env bash
set -euo pipefail

# Konae 0.19.0 compares the cached manifest with a source that already moved
# fileAccess into modules.files. S3 still checks the original manifest when
# opening the app. Match this one publication in both formats.
phase=$1
data=$2
port=$3
legacy=b52b22942eaf11c4f6b48e653bd80cc7344fa30dc3df148b148ff2bcd75c175c
normalized=f2f0b40ed52d5cf05f7f28c19c106087d2f0ed588162fee48f7926d859685908

digest() {
  jq -Sc . "$1" | sha256sum | cut -d' ' -f1
}

for record in "$data"/apps/*/.konae/deployment.json; do
  [[ -f "$record" && ! -L "$record" ]] || continue
  dir=$(dirname "$record")
  [[ ! -e "$dir/rebuild-pending.json" ]] || continue
  case "$phase:$(digest "$record")" in
    "before:$legacy")
      filter='del(.released.manifest.fileAccess)'
      expected=$normalized
      ;;
    "after:$normalized")
      filter='.released.manifest.fileAccess = "app-users"'
      expected=$legacy
      ;;
    *) continue ;;
  esac
  jq -e --slurpfile rec "$record" '
    .modules.files.on == true and .modules.files.fileAccess == "app-users" and
    .released == ($rec[0].released | del(.manifest.fileAccess))
  ' "$dir/../konae.json" >/dev/null || continue

  tmp=$(mktemp "$dir/.metadata.XXXXXXXX")
  trap 'rm -f -- "$tmp"' EXIT
  jq -c "$filter" "$record" > "$tmp"
  [[ $(digest "$tmp") == "$expected" ]]
  chmod --reference="$record" "$tmp"
  mv -fT "$tmp" "$record"
  trap - EXIT
  if [[ "$phase" == after ]]; then
    host=$(jq -r .hostname "$record")
    curl -fsS --noproxy '*' --max-time 360 -H "Host: $host" -H 'X-Forwarded-Proto: https' \
      -o /dev/null "http://127.0.0.1:$port/" || echo 'Konae could not open the recovered app.' >&2
  fi
  break
done
