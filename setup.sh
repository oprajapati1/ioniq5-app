#!/bin/bash
# One-time setup: writes Local.xcconfig with your team and bundle prefix,
# generates the Xcode project, and opens it.
set -euo pipefail
cd "$(dirname "$0")"

if ! command -v xcodegen >/dev/null; then
  if command -v brew >/dev/null; then
    echo "Installing XcodeGen with Homebrew…"
    brew install xcodegen
  else
    echo "XcodeGen is needed: https://github.com/yonaskolb/XcodeGen#installing" >&2
    exit 1
  fi
fi

if [ ! -f Local.xcconfig ]; then
  # Try to read your team ID from the Apple Development certificate Xcode created.
  found=$(security find-certificate -c "Apple Development" -p 2>/dev/null \
    | openssl x509 -noout -subject 2>/dev/null | sed -n 's/.*OU *= *\([A-Z0-9]\{10\}\).*/\1/p' | head -1 || true)
  echo
  echo "Your Apple team ID (Xcode → Settings → Accounts; a free Apple ID works)."
  [ -n "$found" ] && echo "Found one on this Mac: $found"
  read -r -p "Team ID [${found:-leave empty to pick in Xcode}]: " team
  team=${team:-$found}

  default_prefix="com.$(id -un | tr -cd '[:alnum:]' | tr '[:upper:]' '[:lower:]')"
  echo
  echo "A bundle prefix only you use, like com.yourname. The app becomes <prefix>.ioniq."
  read -r -p "Bundle prefix [$default_prefix]: " prefix
  prefix=${prefix:-$default_prefix}

  printf 'BUNDLE_PREFIX = %s\nDEVELOPMENT_TEAM = %s\n' "$prefix" "$team" > Local.xcconfig
  echo "Wrote Local.xcconfig."
fi

xcodegen
echo
echo "Done. In Xcode: pick your iPhone at the top, then press ▶︎ (Cmd-R)."
open Ioniq.xcodeproj
