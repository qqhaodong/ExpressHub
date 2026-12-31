#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export ANDROID_SERIAL="${1:?请输入专用 API 36 模拟器编号，如 emulator-5554}"
shift
if [[ -z ${JAVA_HOME:-} && -x /usr/libexec/java_home ]]; then
  export JAVA_HOME="$(/usr/libexec/java_home -v 17)"
fi
export ANDROID_HOME="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
export PATH="$ANDROID_HOME/platform-tools:$PATH"
[[ $ANDROID_SERIAL =~ ^emulator-[0-9]+$ ]]
[[ $(adb shell getprop ro.kernel.qemu | tr -d '\r') == 1 ]]
[[ $(adb shell getprop ro.build.version.sdk | tr -d '\r') == 36 ]]
./gradlew --console=plain "$@" :app:assembleDebug :app:assembleDebugAndroidTest :app:testDebugUnitTest :app:lintDebug
adb install -r app/build/outputs/apk/debug/app-debug.apk
adb install -r app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk
mkdir -p app/build/reports
# The UI tests use an isolated owner and do not exercise any existing shopping session.
adb shell am instrument -w -e class com.expresshub.app.DeviceTest,com.expresshub.app.JourneyTest \
  com.expresshub.app.debug.test/androidx.test.runner.AndroidJUnitRunner | tee app/build/reports/emulator-test.txt
grep -Eq 'OK \([1-9][0-9]* tests\)' app/build/reports/emulator-test.txt
