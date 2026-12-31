#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
id=${1:?请输入专用 iOS 27 模拟器的 UDID}
xcrun simctl list devices available --json | python3 -c '
import json,sys
assert any(dev["udid"] == sys.argv[1] for os,devices in json.load(sys.stdin)["devices"].items()
           if ".iOS-27-" in os for dev in devices), "只允许 iOS 27 模拟器"
' "$id"
# Explicit simulator and ordinary local test suites only. Live tests require separate opt-in.
xcodebuild -quiet -project ExpressHub.xcodeproj -scheme ExpressHub -configuration Debug \
  -destination "platform=iOS Simulator,id=$id" -derivedDataPath build/DerivedData \
  -parallel-testing-enabled NO test -only-testing:ExpressHubTests/ContractTests \
  -only-testing:ExpressHubUITests/JourneyTests -test-timeouts-enabled YES \
  -default-test-execution-time-allowance 150 -maximum-test-execution-time-allowance 220
recent=$(ls -td build/DerivedData/Logs/Test/*.xcresult | head -1)
xcrun xcresulttool get test-results summary --path "$recent" | python3 -c '
import json,sys
r=json.load(sys.stdin)
print({k:r[k] for k in ("result","totalTestCount","passedTests","failedTests","skippedTests")})
assert r["result"]=="Passed" and r["totalTestCount"]==r["passedTests"] and r["totalTestCount"]>0
'
