#!/bin/bash

# Estas variables serán inyectadas por el wrapper de Nix
# TG_API_KEY_FILE (ruta al secreto de agenix)
# TG_CHAT_ID_FILE
# HOST_NAME
# CURL (ruta al binario de curl)

show_help_info() {
  echo "Usage: $0 [options] [--] [message]"
  echo "Options:
  -t, --title     Set the title
  -s, --severity  Set severity (success, info, warn, error)"
}

fail() {
  printf '%s\n' "$1" >&2
  exit "${2:-1}"
}

send_to_telegram() {
  local text="$1"

  local api_key
  api_key=$(tr -d '\n\r' < "$TG_API_KEY_FILE")

  local chat_id
  chat_id=$(tr -d '\n\r' < "$TG_CHAT_ID_FILE")

  "$CURL" -s --data "chat_id=$chat_id" \
    --data-urlencode "text=$text" \
    --data-urlencode "parse_mode=Markdown" \
    "https://api.telegram.org/bot$api_key/sendMessage"
}

main() {
  local title="Notification" severity="info" message=""

  while [[ $# -gt 0 ]]; do
    case $1 in
      -h|--help) show_help_info; return 0 ;;
      -t|--title) title="$2"; shift ;;
      -s|--severity) severity="$2"; shift ;;
      -m|--message) message="$2"; shift ;;
      *) break ;;
    esac
    shift
  done

  case "$severity" in
    success) emoji="✅" ;;
    info)    emoji="ℹ️" ;;
    warn)    emoji="⚠️" ;;
    *)       emoji="❌" ;;
  esac

  if [[ -z "$message" ]]; then
    message=$(cat -)
  fi

  [[ -z "$message" ]] && message="No msg"

  text="
$emoji  $HOST_NAME: *$title*
\`\`\`
$message
\`\`\`
🕢  $(date +"%Y-%m-%dT%H:%M:%S")
"
  send_to_telegram "$text"
}

main "$@"