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
# It waits up to five minutes for the install and ten for the request.
set -u
serial="${1:?the emulator serial, such as emulator-5554}"
package=com.jashnm.omniden
permission=android.permission.ACCESS_LOCAL_NETWORK
request=cache/omni-grant-local-network

if ! adb -s "$serial" shell dumpsys package permission "$permission" 2>/dev/null |
  grep -qF "Permission [$permission]"; then
  echo "no local network permission on this Android: none needed"
  exit 0
fi
installed=false
for _ in $(seq 1 600); do
  if adb -s "$serial" shell pm path "$package" 2>/dev/null | grep -q '^package:'; then
    installed=true
    break
  fi
  sleep 0.5
done
if [ "$installed" != true ]; then
  echo "$package was not installed on $serial" >&2
  exit 1
fi
for _ in $(seq 1 1200); do
  if adb -s "$serial" shell run-as "$package" ls "$request" >/dev/null 2>&1; then
    adb -s "$serial" shell pm grant "$package" "$permission"
    adb -s "$serial" shell run-as "$package" rm -f "$request"
    echo "granted $permission when the suite asked"
    exit 0
  fi
  sleep 0.5
done
echo "the suite never asked for $permission" >&2
exit 1
