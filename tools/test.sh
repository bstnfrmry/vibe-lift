#!/bin/bash
# Tests the logic and the Mac side, then a real sync from the simulator into a throwaway database.
set -euo pipefail
cd "$(dirname "$0")/.."
(cd Core && swift test 2>&1 | grep -E "Test run|error|✘")
/usr/bin/python3 -m unittest discover mac
data=$(mktemp -d)
/usr/bin/python3 - "$data" <<'PY'
import sys
from datetime import date, timedelta
from pathlib import Path
sys.path.insert(0, "mac")
from mcp_server import Lift
today = date.today(); monday = today - timedelta(today.weekday())
lift = Lift(Path(sys.argv[1]) / "lift.db")
lift.save_week(monday.isoformat(), "Test week", [
    {"id": "lift", "date": today.isoformat(), "kind": "lift", "title": "Lift A", "exercises": [{"name": "Squat", "load": 90, "sets": 3, "low": 4, "high": 6}]},
    {"id": "run", "date": today.isoformat(), "kind": "run", "title": "Easy run", "km": 10}])
lift.import_results([{"date": (today - timedelta(7)).isoformat(), "kind": "lift", "title": "Lift A", "exercises": [{"name": "Squat", "load": 87.5, "reps": [6, 6, 4]}]}])
PY
/usr/bin/python3 mac/receiver.py --simulator --port 8791 --data "$data" & server=$!
phone=$(xcrun simctl create "Vibe Lift test" "iPhone 17")
trap 'kill $server; rm -rf "$data"; xcrun simctl shutdown $phone 2>/dev/null || true; xcrun simctl delete $phone' EXIT
xcrun simctl boot "$phone"
xcrun simctl bootstatus "$phone" >/dev/null
until [ -s "$data/key" ]; do sleep 0.2; done
xcodegen -q
rm -rf build/test.xcresult
TEST_RUNNER_VIBE_URL=http://localhost:8791 TEST_RUNNER_VIBE_KEY=$(cat "$data/key") \
  xcodebuild test -quiet -project VibeLift.xcodeproj -scheme VibeLift -derivedDataPath build -only-testing:VibeLiftUITests/SyncTests \
  -resultBundlePath build/test.xcresult -destination "platform=iOS Simulator,id=$phone"
/usr/bin/python3 - "$data" <<'PY'
import json, sys
from pathlib import Path
sys.path.insert(0, "mac")
from mcp_server import Lift
seen = json.loads(Lift(Path(sys.argv[1]) / "lift.db").week())
logs = {l["session"]: l for l in seen["results"]}
squat = logs["lift"]["exercises"][0]
assert squat["sets"] == [6, 5, None] and squat["note"] == "Knee fine" and squat["load"] == 92.5, squat
run = logs["run"]["workout"]
assert (run["km"], run["minutes"], run["heartRate"]) == (10.04, 50, 141), run
assert set(logs) == {"lift", "run"}, logs       # the false start isn't there
assert list(seen["weights"].values()) == [71.4], seen["weights"]
print("PASS")
PY
