#!/usr/bin/env bash
# Captures App Store / website screenshots on iOS simulators.
#
# Runs integration_test/screenshots_test.dart on each simulator. The test
# prints SCREENSHOT:<name> at each screen and holds still; this script then
# saves the simulator screen, status bar included, to
# build/screenshots/<device>/<name>.png.
#
# Usage: scripts/screenshots.sh ["Device name" ...]
# Defaults to the iPhone 13 Pro Max (1284x2778: the App Store's 6.5" size, and
# the size the support page uses) and the iPhone 18 Pro Max (1320x2868, 6.9").
# Pass "iPad Pro 13-inch (M5)" for the 13" iPad size. A missing simulator is
# created when Xcode has its device type.
set -euo pipefail

cd "$(dirname "$0")/.."

DEVICES=("$@")
if [ ${#DEVICES[@]} -eq 0 ]; then
  DEVICES=("iPhone 13 Pro Max" "iPhone 18 Pro Max")
fi

OUT_ROOT=build/screenshots

# Newest available simulator with this exact name.
udid_for() {
  xcrun simctl list devices available -j | python3 -c '
import json, sys
name = sys.argv[1]
runtimes = json.load(sys.stdin)["devices"]
for runtime in sorted(runtimes, reverse=True):
    for d in runtimes[runtime]:
        if d["name"] == name:
            print(d["udid"]); sys.exit(0)
sys.exit(1)
' "$1"
}

# Creates a simulator of the device type with this name on the newest iOS
# runtime that supports it, and prints its UDID.
create_simulator() {
  local type="com.apple.CoreSimulator.SimDeviceType.$(echo "$1" | tr ' ' '-' | tr -d '()')"
  local runtime
  for runtime in $(xcrun simctl list runtimes available | grep -o 'com.apple.CoreSimulator.SimRuntime.iOS-[0-9-]*' | sort -rV); do
    xcrun simctl create "$1" "$type" "$runtime" 2>/dev/null && return 0
  done
  return 1
}

capture() {
  local name=$1
  local udid
  udid=$(udid_for "$name") || udid=$(create_simulator "$name") ||
    { echo "No simulator named '$name', and none could be created" >&2; return 1; }
  local out="$OUT_ROOT/$(echo "$name" | tr ' ' '-' | tr -d '()')"
  rm -rf "$out" && mkdir -p "$out"

  echo "==> $name ($udid)"
  xcrun simctl boot "$udid" 2>/dev/null || true
  xcrun simctl bootstatus "$udid" -b >/dev/null
  open -a Simulator --args -CurrentDeviceUDID "$udid" 2>/dev/null || true
  xcrun simctl status_bar "$udid" override \
    --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 \
    --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100

  local count=0
  while IFS= read -r line; do
    echo "$line"
    if [[ $line =~ SCREENSHOT:([A-Za-z0-9_-]+) ]]; then
      local shot="${BASH_REMATCH[1]}"
      sleep 1
      xcrun simctl io "$udid" screenshot --type=png "$out/$shot.png" >/dev/null 2>&1
      echo "    saved $out/$shot.png"
      count=$((count + 1))
    fi
  done < <(flutter test integration_test/screenshots_test.dart -d "$udid" 2>&1)

  xcrun simctl status_bar "$udid" clear
  echo "==> $name: $count screenshots in $out"
}

for device in "${DEVICES[@]}"; do
  capture "$device"
done
