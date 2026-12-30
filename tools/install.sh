#!/bin/bash
# Builds the app, installs it on your iPhone, and gives it this Mac's address and key.
# Start mac/receiver.py once first: it creates the key.
set -euo pipefail
cd "$(dirname "$0")/.."
key="$HOME/Library/Application Support/VibeLift/key"
[ -s "$key" ] || { echo "No key yet. Run mac/receiver.py first."; exit 1; }
phone=${PHONE:-$(xcrun devicectl list devices | awk '/iPhone/ { for (i = 1; i <= NF; i++) if ($i ~ /^[0-9A-F-]{36}$/) { print $i; exit } }')}
[ -n "$phone" ] || { echo "No iPhone found."; exit 1; }
name=$(tailscale status --json | /usr/bin/python3 -c 'import json, sys; print(json.load(sys.stdin)["Self"]["DNSName"].rstrip("."))')
xcodegen -q
xcodebuild -quiet -project VibeLift.xcodeproj -scheme VibeLift -derivedDataPath build \
  -destination generic/platform=iOS -allowProvisioningUpdates build
for try in $(seq 360); do
  xcrun devicectl list devices | grep "$phone" | grep -qv unavailable && break
  [ "$try" = 1 ] && echo "Can't see your iPhone. Plug it in, or put it on the same Wi-Fi as this Mac."
  [ "$try" = 360 ] && exit 1
  sleep 5
done
xcrun devicectl device install app --device "$phone" build/Build/Products/Debug-iphoneos/VibeLift.app
# Passed through the environment, so the key isn't in the build or the process list.
export DEVICECTL_CHILD_VIBE_URL="http://$name:8790" DEVICECTL_CHILD_VIBE_KEY=$(cat "$key")
for try in $(seq 120); do
  if out=$(xcrun devicectl device process launch --terminate-existing --device "$phone" com.bastien.vibelift 2>&1); then
    echo "Connected."; exit 0
  fi
  # Locked, or out of reach for a moment.
  [[ $out == *Locked* || $out == *"connection to this device"* || $out == *ControlChannelConnectionError* ]] || { echo "$out"; exit 1; }
  [ "$try" = 1 ] && echo "Unlock your iPhone and keep it near your Mac to finish."
  sleep 5
done
echo "Your iPhone stayed locked or out of reach. Run this again."; exit 1
