#!/bin/bash
# Grants Omni Den the local network permission on an emulator when the
# smoke suite asks for it, so the suite reaches its bulb at 10.0.2.2.
# Android 17 and later ask for it at runtime, and a test cannot tap the
# system dialog. The suite asks by writing the file named below into the
# app's cache, at the point a person would tap Allow: the first run opens
# its engine without the permission, as a new install does, and asks part
# way through. Earlier Android versions have no such permission: the script
# says so and exits. Run it in the background just before the suite:
#
#   tool/grant_local_network.sh emulator-5554 &
#
# It keeps watching for up to [minutes] (default 40, the CI job's limit),
# so a slow build before the install, a reinstall between test files, or a
# second request later in the run are all answered. It never exits on a
# missing install: the build may still be running.
set -u
serial="${1:?the emulator serial, such as emulator-5554}"
minutes="${2:-40}"
package=com.jashnm.omniden
permission=android.permission.ACCESS_LOCAL_NETWORK
request=cache/omni-grant-local-network

if ! adb -s "$serial" shell dumpsys package permission "$permission" 2>/dev/null |
  grep -qF "Permission [$permission]"; then
  echo "no local network permission on this Android: none needed"
  exit 0
fi
end=$(($(date +%s) + minutes * 60))
granted=0
seen_install=false
while [ "$(date +%s)" -lt "$end" ]; do
  if adb -s "$serial" shell pm path "$package" 2>/dev/null | grep -q '^package:'; then
    if [ "$seen_install" != true ]; then
      echo "$package is installed on $serial"
      seen_install=true
    fi
    if adb -s "$serial" shell run-as "$package" ls "$request" >/dev/null 2>&1; then
      adb -s "$serial" shell pm grant "$package" "$permission"
      adb -s "$serial" shell run-as "$package" rm -f "$request"
      granted=$((granted + 1))
      echo "granted $permission when the suite asked ($granted)"
    fi
  elif [ "$seen_install" = true ]; then
    echo "$package was removed; waiting for the next install"
    seen_install=false
  fi
  sleep 0.5
done
if [ "$granted" -eq 0 ]; then
  echo "the suite never asked for $permission in $minutes minutes" >&2
  exit 1
fi
