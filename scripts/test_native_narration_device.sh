#!/usr/bin/env bash
# Run the native service and comic region gates on an already connected device/emulator.
set -euo pipefail
cd "$(dirname "$0")/.."
evidence_dir="$PWD/build/native-narration-device"
mkdir -p "$evidence_dir"
# The headset event is protected; use a userdebug emulator that supports su.
# Physical-device headset/battery-policy verification is a separate manual gate.
adb shell su 0 id | grep -q 'uid=0'
adb logcat -c
cleanup() {
  adb logcat -d > "$evidence_dir/logcat.txt" 2>&1 || true
  adb shell dumpsys activity services com.fqapp.fqapp > "$evidence_dir/services.txt" 2>&1 || true
  adb shell dumpsys power > "$evidence_dir/power.txt" 2>&1 || true
}
trap cleanup EXIT
cd android
./gradlew :app:connectedDebugAndroidTest -Ptarget-platform=android-x64 \
  -Pandroid.testInstrumentationRunnerArguments.class=com.fqapp.fqapp.NativeNarrationServiceTest,com.fqapp.fqapp.ComicRegionPluginTest \
  --no-daemon --max-workers=2
