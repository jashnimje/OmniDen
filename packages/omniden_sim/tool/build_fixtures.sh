#!/usr/bin/env bash
# Rebuilds the compiled test fixtures in test/fixtures/hex from the sketches
# in test/fixtures/sketches, so the tests need no arduino-cli.
#
# Needs arduino-cli with the arduino:avr core and the Servo,
# LiquidCrystal I2C, DHT sensor library and Adafruit Unified Sensor
# libraries. The fixtures were built with arduino:avr 1.8.8, Servo 1.3.0,
# LiquidCrystal I2C 1.1.2 and DHT sensor library 1.4.7; another version
# can change the code a test runs.
set -euo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"
sketches="$here/test/fixtures/sketches"
out="$here/test/fixtures/hex"
build="$(mktemp -d "${TMPDIR:-/tmp}/omniden-sim-fixtures.XXXXXX")"
fqbn="arduino:avr:uno"

mkdir -p "$out"
arduino-cli core list | grep -E '^arduino:avr ' || {
  echo "arduino:avr is not installed: arduino-cli core install arduino:avr@1.8.8" >&2
  exit 1
}

for dir in "$sketches"/*/; do
  name="$(basename "$dir")"
  echo "== $name"
  arduino-cli compile --fqbn "$fqbn" --build-path "$build/$name" \
    --output-dir "$build/$name/out" "$dir" > "$build/$name.log" 2>&1 || {
    cat "$build/$name.log" >&2
    exit 1
  }
  cp "$build/$name/out/$name.ino.hex" "$out/$name.hex"
  grep -E 'Sketch uses|Global variables' "$build/$name.log" || true
done

echo "Wrote $(find "$out" -name '*.hex' | wc -l | tr -d ' ') fixtures to $out"
