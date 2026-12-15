# Circuit Format

> Status: stable, format 1. Read by `loadCircuit` in `lib/src/circuit/validate.dart`.

A lesson or sample declares its circuit once, in this format: the board, the parts, and the nets that join their pins. The simulator runs it, the checks read it, and the app draws the breadboard and the schematic from it. A file is JSON or YAML; YAML is a superset of JSON, so either reads the same.

The workbench saves the same format with a few more keys: where each part and the board sit, and each wire (see Workbench documents). Its nets are then worked out from the drawing.

## Example

```yaml
format: 1
title: Blink an LED
board: uno
layout:
  breadboard: half
  board: left
parts:
  - id: r1
    kind: resistor
    label: 220 Ohm
    props: {ohms: 220}
    place: {hole: e12, orient: right, span: 4}
  - id: led1
    kind: led
    props: {color: green}
    place: {hole: f16, orient: down}
nets:
  - [board.D9, r1.a]
  - name: led
    pins: [r1.b, led1.anode]
    color: yellow
  - [led1.cathode, board.GND]
```

## Top level

| Key | Required | What it is |
| --- | --- | --- |
| `format` | yes | The format version, `1`. A reader refuses a version it does not know. |
| `board` | yes | A board id: `uno`, `nano`, `pico_w`, `pico2_w`, `esp32`, `esp32s3`, `esp32c3`, `esp8266`, `d1_mini`. These are the app's board map ids. |
| `title` | no | Text for the drawing. |
| `parts` | no | A list of parts. Empty when the circuit is the board alone. |
| `nets` | no | A list of nets. |
| `layout` | no | Drawing hints for the whole circuit. |

An unknown key is a warning and is ignored, so a newer file still loads in an older app.

## Parts

Each part is a map:

| Key | Required | What it is |
| --- | --- | --- |
| `id` | yes | Unique in the circuit. A lowercase letter, then lowercase letters, digits and `_`. `board` is taken. |
| `kind` | yes | One of the kinds below. |
| `props` | no | Property values for the kind. A missing property takes its default. |
| `label` | no | Text the drawing shows next to the part, such as `220 Ohm`. |
| `place` | no | A breadboard hint (see Layout hints). |

## Nets

A net is the set of pins one piece of wire, or one breadboard strip, joins. Write it as a list of pins, or as a map with a name and a wire colour:

```yaml
nets:
  - [board.D2, btn.a]
  - name: button
    pins: [btn.b, board.GND]
    color: black
```

A pin is `<part id>.<pin>` or `board.<pin>`. A pin listed in two nets joins them into one, with a warning, as two wires on one hole would.

### Board pins

A board pin is named the way the board prints it, case does not matter:

- **Supplies:** `GND`, `5V`, `3V3` (also `3.3V`, `+3V3`), `VIN`. Every ground pin on a board is the same net, as are every 5 V and every 3.3 V pin. On the Pico boards `VBUS` is 5 V and `VSYS` is `VIN`.
- **Uno and Nano:** `D0` to `D13`, `A0` to `A5` (the Nano adds `A6` and `A7`, analog only), and `SDA` and `SCL`, which are `A4` and `A5`.
- **Pico W and Pico 2 W:** `GP0` to `GP22`, `GP26` to `GP28`.
- **ESP32 boards:** `IO27` as printed on the DevKitC, the bare number on the S3, plus `TX`, `RX`, `VP` and `VN` where printed.
- **ESP8266 boards:** `D0` to `D8`, `A0`, `TX`, `RX`. These are the NodeMCU and D1 mini names, so `D1` is GPIO 5.
- **On every board:** `GPIO<n>` or a bare `<n>` for GPIO n.

Pins the simulator does not model (`RESET`, `AREF`, `EN`, `RUN`) are accepted with a warning and do nothing.

## Part kinds

Pins are listed with the other names a circuit may use for them. Every property is optional unless marked required.

### resistor

Pins `a` (`1`), `b` (`2`).

- `ohms` (required): 0.01 to 1e9.

### led

Pins `anode` (`+`, `a`, `long`), `cathode` (`-`, `k`, `c`, `short`).

- `color`: `red` (default), `orange`, `yellow`, `green`, `blue`, `white`.
- `vf`: forward voltage at the knee, volts. Defaults by colour: 1.8 red, 1.85 orange and yellow, 1.9 green, 2.9 blue and white.
- `rs`: series resistance above the knee, ohms. Defaults to 10, or 15 for blue and white. With the defaults each colour reads its typical forward voltage at 20 mA.
- `max_ma`: the rated current, 20 by default. Above it the LED is flagged.

State: `on`, `current_ma`, `average_ma`, `brightness` (0 to 1: the current averaged over 20 ms over `max_ma`), `overdriven`.

### rgb_led

Pins `r`, `g`, `b`, `common` (`com`).

- `common`: `cathode` (default) or `anode`.
- `max_ma`: per colour, 20 by default.

State: `r`, `g`, `b` (brightness 0 to 1) and `color` as `#rrggbb`.

### button

Pins `a` (`1`), `b` (`2`). A momentary push button: closed while pressed.

- `bounce_ms`: 0 to 50, default 0. Above 0 the contacts chatter for that long on each press and release.

Control: `pressed` (momentary). State: `pressed`, `closed`.

### knob

A potentiometer. Pins `a` (`1`), `wiper` (`w`, `2`), `b` (`3`). At position 0 the wiper is at `a`.

- `ohms`: total resistance, 10000 by default.
- `position`: 0 to 1, default 0.5.

Control: `position` (range 0 to 1). State: `position`, `wiper_volts`.

### light_sensor

A photoresistor. Pins `a` (`1`), `b` (`2`). Its resistance is `r10 * (lux / 10) ^ -gamma`, at most `dark_ohms`.

- `lux`: 0 to 100000, default 300.
- `r10`: resistance at 10 lux, 10000 by default.
- `gamma`: 0.7 by default.
- `dark_ohms`: 1e6 by default.

Control: `lux` (range). State: `lux`, `ohms`.

### buzzer

Pins `pos` (`+`), `neg` (`-`).

- `type`: `passive` (default) sounds at the frequency its pin toggles at, which `tone()` makes. `active` sounds at `frequency` whenever its pin is high.
- `drive`: `piezo` (default) draws almost nothing. `magnetic` is a 16 Ohm coil, flagged on a bare pin.
- `frequency`: the active buzzer's tone, 2300 Hz by default.

State: `sounding`, `frequency_hz` and `duty`, for the app to play.

### servo

Pins `signal` (`sig`, `pwm`), `vcc` (`+`, `v+`), `gnd` (`-`). Needs 4 to 6 V.

- `min_us`, `max_us`: the pulse widths for 0 and 180 degrees, 544 and 2400 by default, the Servo library's.
- `angle`: where the arm starts, 90 by default.
- `degrees_per_second`: how fast the arm turns, 600 by default.

State: `angle` (where the arm is now), `target`, `pulse_us`, `powered`.

### lcd1602_i2c

A character LCD on a PCF8574 I2C backpack. Pins `gnd`, `vcc`, `sda`, `scl`. Needs 4.5 to 5.5 V. `sda` and `scl` must go to the board's I2C pins (A4 and A5 on the Uno).

- `address`: 0x20 to 0x3f, 0x27 by default.
- `columns`: 16 by default. `rows`: 2 by default. A 20x4 is `columns: 20, rows: 4`.

State: `lines` (one string per row; custom characters 0 to 7 show as U+E000 to U+E007), `codes` (the character codes), `custom_chars` (eight rows of five bits each), `cursor` (`[row, column]` when shown), `blink`, `backlight`, `display_on`, `powered`.

### dht22

Pins `vcc` (`+`), `data` (`out`, `sda`), `gnd` (`-`). Needs 3.3 to 6 V.

- `temperature`: -40 to 80 C, default 22.5.
- `humidity`: 0 to 100 %, default 45.
- `pullup`: `true` (default) for the module, which has its own 10 kOhm pull-up on `data`. `false` for a bare sensor.

Controls: `temperature`, `humidity` (ranges). State: `temperature`, `humidity`, `reads`, `powered`.

### hcsr04

Pins `vcc`, `trig`, `echo`, `gnd`. Needs 4.5 to 5.5 V.

- `distance_cm`: 0 to 1000, default 100. Outside 2 to 400 the echo is the 38 ms timeout.
- `air_temperature`: sets the speed of sound, 20 C by default (343.4 m/s).

Control: `distance_cm` (range 2 to 400). State: `distance_cm`, `pings`, `powered`.

### diode

Pins `anode` (`a`, `+`), `cathode` (`k`, `c`, `-`).

- `model`: `1n4007` (default, 0.7 V), `1n4148` (0.62 V), `1n5819` (0.3 V).

### motor

A small DC motor. Pins `a` (`+`, `1`), `b` (`-`, `2`).

- `ohms`: winding resistance, 10 by default. The stall current is the supply over this.
- `rated_volts`: 5 by default. `rpm`: no-load speed at the rated voltage.

State: `volts`, `current_ma`, `speed` (-1 to 1), `rpm`.

### relay

A bare relay. Pins `coil1` (`coil+`), `coil2` (`coil-`), `com`, `no`, `nc`.

- `coil_ohms`: 70 by default. `coil_volts`: 5 by default. The contact pulls in at 75 % of the rated coil current and drops out below 25 %.

State: `energized`, `coil_ma`.

## Layout hints

Hints tell the drawing where things go. The simulator ignores them, and the drawing may move a part when a hint does not fit.

```yaml
layout:
  breadboard: half      # none, mini (17 columns), half (30) or full (63)
  rails: split          # full boards only: split (the default) or continuous
  board: left           # where the board sits: left, top or right
```

`rails` says how a full breadboard's power rails run, as 830-hole boards come both ways. `split` (the default) makes each rail two strips, columns 1 to 31 and 32 to 63, with a gap between them that only a wire bridges; `continuous` makes each rail one strip end to end. A half or mini board's rails are always continuous, so the key is ignored on them. The wiring checks warn when a part on one half of a split rail relies on a supply wired to the other half.

On a part, `place` puts its first pin (the first in its list above) in a hole:

- `hole`: a row letter and a column. Rows `a` to `j` are the terminal strips, `w` and `x` the top power rails, `y` and `z` the bottom ones, so `e12` is row e, column 12.
- `orient`: the way the rest of the pins run from the first: `right` (default), `down`, `left` or `up`.
- `span`: for parts with bendable legs, how many holes from the first pin to the last.

On a net, `color` is the wire colour.

## Workbench documents

The workbench edits a circuit as a drawing: each part placed or seated in breadboard holes, and each wire with its two ends, its bends and its colour. It saves that drawing in the same format with the keys below added, so the format stays at version 1 and a file with only nets reads as it always has.

```yaml
format: 1
title: Blink an LED
board: uno
layout: {breadboard: half, board: left, board_at: {x: -17, y: 5}}
parts:
  - id: r1
    kind: resistor
    label: 220 Ohm
    props: {ohms: 220}
    seat: {a: e12, b: e16}
  - id: led1
    kind: led
    props: {color: green}
    seat: {anode: f16, cathode: f17}
nets:
  - pins: [board.D9, r1.a]
  - pins: [board.GND, led1.cathode]
  - pins: [r1.b, led1.anode]
wires:
  - {id: w1, from: board.D9, to: a12, color: yellow}
  - {id: w2, from: d16, to: g16, color: green}
  - {id: w3, from: j17, to: y17, color: black}
  - {id: w4, from: board.GND, to: y1, color: black}
```

### Where things sit

Positions are on a grid of 0.1 inch, one hole pitch. x runs right and y runs down, and hole w1 is at (0, 0). Across the breadboard the rows sit at x 0 (w), 1 (x), 3 to 7 (a to e), 10 to 14 (f to j), 16 (y) and 17 (z); column n is at y n - 1.

On a part, one of:

- `seat`: the hole each pin is in, `{anode: f16, cathode: f17}`. The pins go in a straight line along a row or down a column. A two-pin part's legs reach any number of holes; the pins of a part with more sit one hole apart.
- `at`: where the part's first pin is, `{x: -10, y: 40}`, for a part off the breadboard. `rot` turns it 0, 90, 180 or 270 degrees clockwise about that pin, and `span` sets how many holes a two-pin part's legs reach when it is not the kind's own (4 for a resistor or diode, 2 for a button, buzzer or motor, 1 for the rest).

`flip: true` mirrors a part's pins along their row, so its two ends swap holes. `layout.board_at` is where the board's top left corner sits.

A part with neither `seat` nor `at` is placed as Layout hints place it.

### Wires

`wires` is a list of wires. Each has an `id`, two ends `from` and `to`, optional `bends` (a list of `[x, y]` grid points between the ends) and a `color`: `black`, `red`, `yellow`, `green`, `blue`, `orange`, `purple`, `white`, `brown` or `grey`. An end is a part pin (`led1.anode`), a board pin (`board.D9`) or a breadboard hole (`e12`).

### The nets come from the drawing

In a file with `wires`, seats or places, the nets are worked out and the file's own `nets` are not read for joining. Two pins are joined when a wire runs between them, when they sit in one strip, or through any chain of those:

- Each column of rows a to e is one strip, and so is each column of f to j. The channel between e and f joins nothing.
- Each rail is one strip down its length. On a full breadboard with `rails: split` (the default) each rail is split in the middle: columns 1 to 31 and 32 to 63 are two strips.
- A hole holds one lead. A pin or wire end pushed into a hole another lead already holds is not in it, and a pin that is in no hole and has no wire is open.

The workbench writes the worked-out `nets` too, with their names, so a reader that knows only nets runs the same circuit. When a file's `nets` join something other than its wires do, loading warns and the wires are used.

### Laid out from nets

A file with only nets and layout hints opens in the workbench laid out: the board beside the breadboard, each part seated where its `place` hint says when that keeps every strip to one net, or in the next free strips when it does not, and the parts in `offBoardKinds` (servo, LCD, motor, relay) hung below on wires. Wires are then added, supply nets on the rails and the others as a chain from the board pin through each strip, until the drawing joins exactly what the nets join.

## Checks on the file

`loadCircuit` returns every issue at once, each with where it is (`parts[2].props.ohms`) and a plain message. Errors stop the circuit from loading:

- the text is not JSON or YAML, or not a map
- a missing or unknown `format` or `board`
- a part with no id, an id that breaks the id rule or repeats, or an unknown kind
- a required property missing, or a value of the wrong type or out of range
- a pin written wrongly, naming a part that does not exist, or a pin the part or board does not have
- a hole that is not a hole, or past the breadboard's columns
- a seat whose holes do not fit the part, or a wire end that is not a pin or a hole on the bench

Warnings load but are listed: unknown keys and properties, pins left unconnected, a pin in two nets, a net with one pin, board pins the simulator does not model, and nets that disagree with a workbench file's wires.

## Versions

The version changes only when an existing file would read differently. New part kinds, properties and optional keys are added within format 1.
