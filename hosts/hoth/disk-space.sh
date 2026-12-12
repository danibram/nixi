#!/usr/bin/env bash
set -euo pipefail

available=$(df -B1 --output=avail / | tail -n 1)
[[ $available =~ ^[[:space:]]*[0-9]+$ ]] || exit 1
gib=$((1024 ** 3))
state="$STATE_DIRECTORY/level"
previous=success
if [[ -f $state ]]; then
  read -r previous < "$state"
fi

level=success
if (( available < 4 * gib )); then
  level=error
elif (( available < 8 * gib )); then
  level=warning
fi

if [[ $level != "$previous" ]]; then
  notify -t "Disk space" -s "$level" -m "$((available / 1048576)) MiB free on /" |
    jq -e '.ok == true' >/dev/null
  printf '%s\n' "$level" > "$state.tmp"
  mv "$state.tmp" "$state"
fi
