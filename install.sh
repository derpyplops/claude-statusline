#!/usr/bin/env bash
# Install claude-statusline into ~/.claude/settings.json.
# Safe to re-run; backs up any existing statusline config.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
STATUSLINE="$SCRIPT_DIR/statusline.sh"
SETTINGS="$HOME/.claude/settings.json"

if [[ ! -x "$STATUSLINE" ]]; then
  chmod +x "$STATUSLINE"
fi

if ! command -v jq >/dev/null 2>&1; then
  echo "error: jq is required (brew install jq / apt install jq)" >&2
  exit 1
fi

mkdir -p "$HOME/.claude"

if [[ -f "$SETTINGS" ]]; then
  cp "$SETTINGS" "$SETTINGS.bak.$(date +%s)"
  tmp=$(mktemp)
  jq --arg cmd "$STATUSLINE" '.statusLine = {type: "command", command: $cmd}' "$SETTINGS" >"$tmp"
  mv "$tmp" "$SETTINGS"
else
  cat >"$SETTINGS" <<EOF
{
  "statusLine": {
    "type": "command",
    "command": "$STATUSLINE"
  }
}
EOF
fi

echo "installed: $STATUSLINE"
echo "settings:  $SETTINGS"
if ! command -v ccusage >/dev/null 2>&1; then
  echo "note: install ccusage (npm i -g ccusage) to enable the 5-hour block meter"
fi
