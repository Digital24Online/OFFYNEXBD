#!/usr/bin/env bash
set -euo pipefail

log_file="$(mktemp)"
trap 'rm -f "$log_file"' EXIT

wait_for_android_services() {
  for attempt in $(seq 1 60); do
    if ! timeout --signal=TERM --kill-after=5s 10s adb -s emulator-5554 get-state >/dev/null 2>&1; then
      echo "Android emulator is not online (attempt $attempt/60)."
      sleep 5
      continue
    fi
    package_output="$(timeout --signal=TERM --kill-after=5s 10s adb -s emulator-5554 shell cmd package list packages 2>&1 || true)"
    activity_output="$(timeout --signal=TERM --kill-after=5s 10s adb -s emulator-5554 shell dumpsys activity activities 2>&1 || true)"
    if grep -q '^package:' <<<"$package_output" &&
       ! grep -q "Can't find service:" <<<"$activity_output"; then
      echo "Android PackageManager and ActivityManager are ready."
      return 0
    fi
    if (( attempt % 6 == 0 )); then
      echo "Waiting for Android system services ($((attempt * 5))/300 seconds)."
      echo "PackageManager: $(tail -n 1 <<<"$package_output")"
      echo "ActivityManager: $(tail -n 1 <<<"$activity_output")"
    fi
    sleep 5
  done

  echo "Android system services did not become ready; collecting bounded diagnostics."
  timeout --signal=TERM --kill-after=5s 10s adb -s emulator-5554 shell getprop sys.boot_completed || true
  timeout --signal=TERM --kill-after=5s 10s adb -s emulator-5554 shell ps -A 2>&1 | grep -E 'system_server|systemui' || true
  timeout --signal=TERM --kill-after=5s 10s adb -s emulator-5554 logcat -d -t 300 2>&1 | tail -n 120 || true
  return 1
}

timeout --signal=TERM --kill-after=10s 300s adb -s emulator-5554 wait-for-device
wait_for_android_services

echo "Starting Writer keyboard integration test with a 12-minute hard limit."
if timeout --signal=TERM --kill-after=20s 12m flutter test integration_test/writer_keyboard_test.dart -d emulator-5554 2>&1 | tee "$log_file"; then
  echo "Writer keyboard integration completed successfully."
  exit 0
else
  test_status=$?
fi

echo "Writer keyboard integration failed (exit $test_status); collecting bounded emulator diagnostics."
timeout --signal=TERM --kill-after=5s 10s adb devices -l || true
timeout --signal=TERM --kill-after=5s 10s adb -s emulator-5554 shell dumpsys activity activities 2>&1 | tail -n 100 || true
timeout --signal=TERM --kill-after=5s 10s adb -s emulator-5554 logcat -d -t 500 2>&1 | tail -n 160 || true
exit "$test_status"
