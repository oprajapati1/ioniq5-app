#!/bin/bash
# Keeps IONIQ 5 running on your iPhone with a free Apple ID.
#
# Apps signed with a free account stop opening after 7 days. This rebuilds the
# app and reinstalls it over Wi-Fi (or USB), which restarts the 7 days. Your
# login and settings stay.
#
#   ./renew.sh              rebuild and reinstall now
#   ./renew.sh --schedule   do it automatically when it's within 2 days of expiring
#   ./renew.sh --unschedule stop doing it automatically
#   ./renew.sh --status     when it expires, and the last automatic run
#
# For the automatic runs, the Mac has to be on, awake and logged in, and the
# iPhone on the same Wi-Fi with "Connect via network" turned on once in Xcode
# (Window → Devices and Simulators, with the phone plugged in).
set -euo pipefail

cd "$(dirname "$0")"
ROOT="$(pwd)"
LABEL="com.ioniq5.renew"
AGENT="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/ioniq5-renew.log"
APP="build/Build/Products/Debug-iphoneos/Ioniq.app"
RENEW_WITHIN_DAYS=${RENEW_WITHIN_DAYS:-2}
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

if [[ -z "${DEVELOPER_DIR:-}" ]]; then
  DEVELOPER_DIR="$(xcode-select -p 2>/dev/null || true)"
  [[ "$DEVELOPER_DIR" == *CommandLineTools* || -z "$DEVELOPER_DIR" ]] && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
  export DEVELOPER_DIR
fi

log() { echo "$(date '+%Y-%m-%d %H:%M')  $*" | tee -a "$LOG"; }
notify() { osascript -e "display notification \"$1\" with title \"IONIQ 5\"" >/dev/null 2>&1 || true; }

# Seconds since 1970 when the installed build's signature expires, or 0.
expiry() {
  [[ -f "$APP/embedded.mobileprovision" ]] || { echo 0; return; }
  security cms -D -i "$APP/embedded.mobileprovision" 2>/dev/null \
    | plutil -extract ExpirationDate raw -o - - 2>/dev/null \
    | { read -r d && date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$d" +%s 2>/dev/null || echo 0; }
}

# Xcode reuses a cached profile until it runs out, so a renewal near the end
# wouldn't move the date. Forget the cached one so Xcode makes a fresh 7-day one.
forget_profile() {
  [[ -f "$APP/embedded.mobileprovision" ]] || return 0
  local uuid; uuid="$(security cms -D -i "$APP/embedded.mobileprovision" 2>/dev/null | plutil -extract UUID raw -o - - 2>/dev/null)"
  [[ -n "$uuid" ]] || return 0
  rm -f "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles/$uuid.mobileprovision" \
        "$HOME/Library/MobileDevice/Provisioning Profiles/$uuid.mobileprovision"
  log "Asked Xcode for a fresh profile (the old one ends soon)."
}

# The first real iPhone Xcode can reach (USB or Wi-Fi), or $DEVICE_ID.
find_iphone() {
  if [[ -n "${DEVICE_ID:-}" ]]; then echo "$DEVICE_ID"; return; fi
  local json; json="$(mktemp)"
  xcrun devicectl list devices --json-output "$json" >/dev/null 2>&1 || true
  python3 - "$json" <<'PY'
import json, sys
try:
    devices = json.load(open(sys.argv[1]))["result"]["devices"]
except Exception:
    sys.exit(0)
for d in devices:
    hw = d.get("hardwareProperties", {})
    if hw.get("platform") == "iOS" and hw.get("reality") == "physical" \
       and d.get("connectionProperties", {}).get("tunnelState") != "unavailable":
        print(hw.get("udid", d.get("identifier", "")))
        break
PY
  rm -f "$json"
}

renew() {
  local device; device="$(find_iphone)"
  if [[ -z "$device" ]]; then
    log "No iPhone found. Plug it in, or check it's on the same Wi-Fi with 'Connect via network' on."
    return 1
  fi
  log "Building for $device…"
  command -v xcodegen >/dev/null && xcodegen -q
  if ! xcodebuild -project Ioniq.xcodeproj -scheme Ioniq -destination "id=$device" \
       -derivedDataPath build -allowProvisioningUpdates -skipPackagePluginValidation build \
       >>"$LOG" 2>&1; then
    log "Build failed. Details above in $LOG."
    return 1
  fi
  log "Installing…"
  if ! xcrun devicectl device install app --device "$device" "$APP" >>"$LOG" 2>&1; then
    log "Install failed. Is the iPhone unlocked and nearby?"
    return 1
  fi
  local until; until="$(expiry)"
  log "Done. Good until $(date -r "$until" '+%a %b %-d, %-I:%M %p')."
}

case "${1:-}" in
  --auto)
    now=$(date +%s); until=$(expiry)
    if (( until - now > RENEW_WITHIN_DAYS * 86400 )); then exit 0; fi
    forget_profile
    if renew; then
      notify "Renewed on your iPhone for another 7 days."
    else
      notify "Couldn't renew the app. It expires $(date -r "$until" '+%a %-I:%M %p'). Open Terminal: ./renew.sh"
    fi
    ;;
  --schedule)
    mkdir -p "$(dirname "$AGENT")" "$(dirname "$LOG")"
    cat >"$AGENT" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>/bin/bash</string><string>$ROOT/renew.sh</string><string>--auto</string></array>
  <key>StartInterval</key><integer>14400</integer>
  <key>RunAtLoad</key><true/>
  <key>StandardOutPath</key><string>/dev/null</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict>
</plist>
PLIST
    launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
    launchctl bootstrap "gui/$(id -u)" "$AGENT"
    echo "Scheduled. Every 4 hours the Mac checks, and reinstalls when the app is within"
    echo "$RENEW_WITHIN_DAYS days of expiring. Log: $LOG"
    echo "Keep this folder where it is; it runs $ROOT/renew.sh."
    ;;
  --unschedule)
    launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
    rm -f "$AGENT"
    echo "Automatic renewal is off."
    ;;
  --status)
    until=$(expiry)
    if (( until > 0 )); then
      echo "Current build is good until $(date -r "$until" '+%a %b %-d, %-I:%M %p')."
    else
      echo "No signed iPhone build yet. Run ./renew.sh."
    fi
    if [[ -f "$AGENT" ]]; then echo "Automatic renewal: on."; else echo "Automatic renewal: off (./renew.sh --schedule)."; fi
    [[ -f "$LOG" ]] && { echo "Last log lines:"; grep '^20' "$LOG" | tail -n 3; }
    ;;
  "")
    mkdir -p "$(dirname "$LOG")"
    now=$(date +%s)
    (( $(expiry) - now < RENEW_WITHIN_DAYS * 86400 )) && forget_profile
    renew
    ;;
  *)
    sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'
    exit 1
    ;;
esac
