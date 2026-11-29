#!/usr/bin/env bash
# Writes env.json (git-ignored) with the public Google OAuth web client id,
# read from the webscrapper project's .env. The client secret is never copied.
set -euo pipefail
src="${1:-}"
[ -n "$src" ] && id=$(grep -E "^GOOGLE_CALENDAR_CLIENT_ID=" "$src" | head -1 | cut -d= -f2- | tr -d "\"' \r") || id="${GOOGLE_WEB_CLIENT_ID:-}"
[ -n "$id" ] || { echo "GOOGLE_CALENDAR_CLIENT_ID not found in $src" >&2; exit 1; }
printf '{"GOOGLE_WEB_CLIENT_ID":"%s"}\n' "$id" > "$(dirname "$0")/../env.json"
echo "env.json written"
