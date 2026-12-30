#!/bin/bash
# Keeps the receiver running: starts it at login and again if it stops.
#   tools/service.sh on | off | status
set -euo pipefail
name=com.bastien.vibelift.receiver
plist="$HOME/Library/LaunchAgents/$name.plist"
data="$HOME/Library/Application Support/VibeLift"
receiver="$(cd "$(dirname "$0")/.." && pwd)/mac/receiver.py"
stop() {
  launchctl bootout "gui/$UID/$name" 2>/dev/null || true
  while launchctl print "gui/$UID/$name" >/dev/null 2>&1; do sleep 0.2; done
}
case "${1:-}" in
  on)
    mkdir -p "$data" "$HOME/Library/LaunchAgents"
    chmod 700 "$data"
    stop
    # If Tailscale isn't up yet, the receiver exits and launchd tries again 30 seconds later.
    /usr/bin/python3 - "$plist" "$name" "$receiver" "$data/receiver.log" <<'PY'
import plistlib, sys
path, name, receiver, log = sys.argv[1:]
with open(path, "wb") as f:
    plistlib.dump({"Label": name, "ProgramArguments": ["/usr/bin/python3", receiver], "RunAtLoad": True, "KeepAlive": True,
                   "ThrottleInterval": 30, "Umask": 0o077, "StandardOutPath": log, "StandardErrorPath": log}, f)
PY
    launchctl bootstrap "gui/$UID" "$plist"
    echo "On. Log: $data/receiver.log" ;;
  off) stop; rm -f "$plist"; echo "Off." ;;
  status)
    launchctl print "gui/$UID/$name" 2>/dev/null | grep -E "^	(state|pid|last exit code)" || echo "Off."
    tail -n 5 "$data/receiver.log" 2>/dev/null || true ;;
  *) echo "Usage: tools/service.sh on | off | status"; exit 1 ;;
esac
