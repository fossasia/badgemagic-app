#!/bin/bash
# Takes the screenshots on a booted iOS simulator.
# Usage: DEVICE_NAME=<name> ios-screenshots.sh <simulator udid>
#
# "flutter drive" reads the address of the app from the simulator log and waits
# for it without a time limit. Sometimes the address never arrives, so start
# again if there is no connection. Failures after that are not retried.

set -euo pipefail
set -m # Gives each background job its own process group

UDID="$1"
APP=build/ios/iphonesimulator/Runner.app
ATTEMPTS=3
CONNECT_TIMEOUT="${CONNECT_TIMEOUT:-180}"

bundle_id=$(plutil -extract CFBundleIdentifier raw "$APP/Info.plist")
log=$(mktemp)

for attempt in $(seq "$ATTEMPTS"); do
  : > "$log"
  flutter drive --no-pub --use-application-binary="$APP" \
    --driver=test_integration/test_driver.dart \
    --target=test_integration/screenshots.dart \
    -d "$UDID" 2>&1 | tee "$log" &
  group=$(jobs -p %%)

  SECONDS=0
  while true; do
    if grep -q "Connected to Flutter application" "$log" || ! kill -0 -- "-$group" 2> /dev/null; then
      status=0
      wait %% || status=$?
      exit "$status"
    fi
    [ "$SECONDS" -lt "$CONNECT_TIMEOUT" ] || break
    sleep 2
  done

  echo "::warning::No connection to the app after $CONNECT_TIMEOUT seconds (attempt $attempt of $ATTEMPTS)"
  kill -- "-$group" 2> /dev/null || true
  wait %% 2> /dev/null || true
  xcrun simctl terminate "$UDID" "$bundle_id" || true
done

exit 1
