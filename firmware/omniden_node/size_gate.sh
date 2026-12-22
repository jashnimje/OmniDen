#!/bin/bash
# The size gate check.sh holds every firmware build to:
#
#   size_gate.sh PROFILE JSON LOG
#
# JSON is `arduino-cli compile --format json` output and LOG the build's
# compiler output. Prints one "size PROFILE text|data: USED of MAX bytes"
# line per section and exits 1 when a section passes its board's limit or
# no size could be read. The program is held to upload.maximum_size and the
# globals to upload.maximum_data_size, as arduino-cli measures them. A
# board whose core sets no upload.maximum_size (the ESP8266's) is held to
# what its own size step reports.
set -uo pipefail
profile="$1"
json="$2"
log="$3"

prop() {
  jq -r --arg key "$1=" '(.builder_result.build_properties // [])[] | select(startswith($key)) | ltrimstr($key)' "$json" 2> /dev/null
}

too_big=0
check() {
  echo "size $profile $1: $2 of $3 bytes${4:-}"
  if [ "$3" -gt 0 ] && [ "$2" -gt "$3" ]; then too_big=1; fi
}

sizes="$(jq -r '(.builder_result.executable_sections_size // [])[] | "\(.name) \(.size) \(.max_size)"' "$json" 2> /dev/null)"
flash_limit="$(prop upload.maximum_size)"
data_limit="$(prop upload.maximum_data_size)"
if [ -n "$sizes" ]; then
  while read -r name size max; do
    check "$name" "$size" "$max"
  done <<< "$sizes"
elif [ -n "$flash_limit" ]; then
  # arduino-cli stops a build that does not fit before it reports sections,
  # but its log still says what the sketch uses.
  text="$(sed -n 's/^Sketch uses \([0-9]*\) bytes.*/\1/p' "$log" | head -1)"
  data="$(sed -n 's/^Global variables use \([0-9]*\) bytes.*/\1/p' "$log" | head -1)"
  if [ -z "$text" ]; then
    echo "no size report for the $profile build, which sets upload.maximum_size $flash_limit"
    exit 1
  fi
  check text "$text" "$flash_limit"
  if [ -n "$data" ] && [ -n "$data_limit" ]; then check data "$data" "$data_limit"; fi
else
  flash="$(sed -n 's|.*Code in flash.*used \([0-9]*\) / \([0-9]*\) bytes.*|\1 \2|p' "$log" | head -1)"
  ram="$(sed -n 's|.*Variables and constants in RAM.*used \([0-9]*\) / \([0-9]*\) bytes.*|\1 \2|p' "$log" | head -1)"
  if [ -z "$flash" ] || [ -z "$ram" ]; then
    echo "no size report for the $profile build"
    exit 1
  fi
  read -r used max <<< "$flash"
  check text "$used" "$max" " (the core's flash layout)"
  read -r used max <<< "$ram"
  check data "$used" "${data_limit:-$max}"
fi
exit "$too_big"
