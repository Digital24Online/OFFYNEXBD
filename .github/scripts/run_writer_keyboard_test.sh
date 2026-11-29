#!/usr/bin/env bash
set -euo pipefail

log_file="$(mktemp)"
trap 'rm -f "$log_file"' EXIT

# A hosted emulator can report boot completion before Android services are
# ready. Bound every wait so a dead/offline emulator cannot consume the job's
# entire 40-minute timeout.
wait_for_android_services() {
  for attempt in $(seq 1 36); do
    if ! timeout --signal=TERM --kill-after=5s 10s adb -s emulator-5554 get-state >/dev/null 2>&1; then
      echo "Android emulator is not online (attempt $attempt/36)."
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
      echo "Waiting for Android system services ($((attempt * 5))/180 seconds)."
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

timeout --signal=TERM --kill-after=10s 180s adb -s emulator-5554 wait-for-device
wait_for_android_services

for attempt in 1 2 3; do
  echo "Writer keyboard integration attempt $attempt/3"
  # Cap the test itself. ADB can become offline after APK installation on
  # heavily loaded hosted emulators; never let that stall the whole workflow.
  if timeout --signal=TERM --kill-after=15s 8m flutter test integration_test/writer_keyboard_test.dart -d emulator-5554 2>&1 | tee "$log_file"; then
    echo "Writer keyboard integration completed successfully."
    exit 0
  else
    test_status=$?
  fi

  if ! grep -Eqi 'HTTP 429|status code 429|Could not GET|Gradle threw an error while downloading artifacts|Could not resolve .* from .*' "$log_file"; then
    echo "Writer keyboard integration failed (exit $test_status); collecting bounded emulator diagnostics."
    timeout --signal=TERM --kill-after=5s 10s adb devices -l || true
    timeout --signal=TERM --kill-after=5s 10s adb -s emulator-5554 shell dumpsys activity activities 2>&1 | tail -n 80 || true
    timeout --signal=TERM --kill-after=5s 10s adb -s emulator-5554 logcat -d -t 300 2>&1 | tail -n 120 || true
    exit "$test_status"
  fi

  if [ "$attempt" -lt 3 ]; then
    echo "Transient Gradle dependency/network error; retrying in $((attempt * 30)) seconds."
    sleep "$((attempt * 30))"
  fi
done

exit 1
