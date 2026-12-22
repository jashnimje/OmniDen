# Lesson Format

> Status: stable, format 1. Read by `LessonSet.read` in `packages/omniden_engine/lib/src/learn/lesson.dart` and checked by `validateLessons` in `lesson_validate.dart`.

The lessons live here, one folder per lesson, grouped by track. The engine embeds them as generated Dart (`dart run tool/embed_lessons.dart`), so the CLI, the app and agents read the same lessons offline. Every lesson has a circuit in the simulator's format, a sketch, its compiled program, two or three exercises and a three-question quiz.

## Layout

```text
lessons/
  tracks.yaml                      the tracks, in order
  FORMAT.md                        this file
  <track>/<nn>-<slug>/             one lesson, such as uno/06-button-led
    lesson.md                      front matter, then the seven sections
    circuit.yaml                   the circuit, packages/omniden_sim/FORMAT.md
    sketch/sketch.ino              the sketch
    sketch/sketch.hex              the sketch compiled for the board
    exercises/<n>-<slug>/          one exercise, numbered 1, 2, 3
      exercise.yaml                title, task, hint and check
      circuit.yaml                 only when the exercise changes the circuit
      answer/answer.ino            a sketch that passes the check
      answer/answer.hex            the answer compiled for the board
```

A board with no chip model (the ESP32 family, the ESP8266 boards and the Pico boards) runs its lessons' sketches from their source on the interpreter, so its lessons have no `.hex` files, and `tool/lesson_hex.dart` skips them.

- `<nn>` is the lesson's number in its track, two digits. `<slug>` is lowercase words joined by `-`. The lesson id is `<track>-<nn>`, such as `uno-06`.
- The `.hex` files are built by `dart run tool/lesson_hex.dart` (from `packages/omniden_engine`) with arduino-cli and the pinned `arduino:avr` 1.8.8 core. CI rebuilds them and fails when a checked-in one is stale.
- A lesson number keeps its meaning forever, so a learner's finished lessons stay finished. A new lesson takes a new number.

## tracks.yaml

```yaml
tracks:
  - id: uno
    title: Uno and Nano
    summary: What the track teaches, in one sentence.
    boards: [uno, nano]      # board ids from the circuit format; the first is the default
    after: [foundations]     # tracks to take first
```

## lesson.md

The file starts with YAML front matter between two `---` lines, then the seven sections as `##` headings, in this order and each once: `Learn`, `Wire`, `Code`, `Simulate`, `Build`, `Try it`, `Done`. Use `###` and below inside a section. No text comes before `## Learn`. A `### Scene:` line places a drawing, below.

### Front matter

| Key | Required | What it is |
| --- | --- | --- |
| `id` | yes | `<track>-<nn>`, matching the folder. |
| `track` | yes | The track id, matching the parent folder. |
| `number` | yes | The lesson's number in the track, matching the folder. |
| `title` | yes | Plain words, sentence case. |
| `plan` | no | The lesson's number in the learner's own learning plan, which `learn.import` matches sketch folders on. |
| `board` | yes | The board the circuit and sketch are for. It must be one of the track's boards and the circuit's board. |
| `goal` | yes | One sentence: what the learner can do at the end. |
| `parts` | yes | `[{name, kind?, count?}]`. `kind` is the simulator part kind, so the app can mark each part as had or missing. `[]` for the board alone. |
| `safety` | no | A note shown in front, before anything is wired. |
| `needs` | no | Part kinds the simulator does not model yet. While any is listed, the circuit holds only the parts it does model, and the check is not run in the simulator. |
| `datasheet` | no | The datasheet section to read. |
| `check` | yes | How the lesson proves it works, below. |
| `quiz` | yes | Exactly three questions, below. |
| `next` | no | The lesson after this one, when it is not the next by number. |

### The sections

1. **Learn:** the idea in a few short paragraphs. A `### Good practice` subsection, a list of short habits each with its reason, shows in front in its own card: the building and coding habits this lesson is where a learner meets. A `### The deeper idea` subsection holds what can stay collapsed.
2. **Wire:** one line per connection, written `pin 9 -> 220 Ohm resistor -> LED long leg`, plus why each pin was picked and any number that matters (the current, the voltage).
3. **Code:** the lines that matter, each in a short code block with a sentence or two on what it does.
4. **Simulate:** what to do in the simulator and what to look for, and what the check does. For a lesson with `needs`, say which part the simulator lacks and what still runs.
5. **Build:** wiring and flashing the real board, and what to do when it does not work.
6. **Try it:** one or two sentences introducing the exercises. The app lists the exercises from `exercises/` below it.
7. **Done:** what was learned, in two or three sentences, and what comes next. The app shows the quiz below it.

## Scenes

A scene is a small drawing the app makes in a section, from the same models the simulator uses: the DC solver for a circuit idea, the board maps for pins, the simulator's own button for bounce, and the part models' timings for a protocol. A lesson ships no picture of a circuit. A scene is one line on its own, in any section, where the drawing goes:

```text
### Scene: divider (r1: 10k, r2: 4k7)
```

The kind comes first, then the values in brackets, `name: value` with commas between, each name once. A value is a number with an SI prefix where it helps (`4k7`, `100u`, `25%`), a word from a list, `yes` or `no`, a board pin (`D9`, `IO25`), board pins with spaces between (`D9 A0`), or text with no commas (`den/temp`). A value left out takes its default. `board` draws the scene for another board than the lesson's, such as `board: esp32` in a lesson that compares the two. Write the paragraph that explains the drawing right after it, so the words and the picture sit together.

Each scene has controls for the values marked live below, so the learner can change them and watch the labels follow: a slider for a number, a switch for yes or no, a choice for a word. It has a sentence for a screen reader that says what it shows with its values, and on a device set to reduce motion it draws a still in place of the animation.

| Kind | Shows | Values (default), live ones marked * |
| --- | --- | --- |
| `loop` | A supply, a switch, a resistor and an LED in one loop, current flowing only while it is closed | `volts`* (5), `ohms`* (470), `color` (red), `closed`* (yes) |
| `ohms-law` | One resistor on a supply, with I = V / R worked out | `volts`* (5), `ohms`* (1k) |
| `divider` | Two resistors sharing the supply | `volts`* (5), `r1`* (10k), `r2`* (10k) |
| `pull` | A button on an input pin with a pull-up, a pull-down or nothing | `mode`* (up, down or none), `ohms` (10k), `pressed`* (no), `board` |
| `led-resistor` | A board pin lighting an LED through its resistor, with the pin's rating | `ohms`* (220), `color` (red), `board` |
| `pwm-brightness` | PWM duty and how bright the LED looks | `duty`* (50 %), `hz` (490), `ohms` (220), `board` |
| `adc` | A voltage becoming a reading, with the board's converter and attenuation | `volts`* (2.5), `atten`* (0db, 2.5db, 6db or 11db), `board` |
| `transistor` | A pin switching a load through an NPN transistor | `volts`* (5), `base` (1k), `load` (100), `on`* (yes), `board` |
| `relay` | A coil pulling a contact, and the flyback diode | `volts`* (5), `coil` (70), `on`* (yes), `diode`* (yes) |
| `capacitor` | A capacitor charging through a resistor, with R x C marked | `volts`* (5), `ohms`* (10k), `farads`* (100u) |
| `breadboard` | The joined strips and rails, split rails on a full board | `size` (mini, half or full), `rails`* (split or continuous), `hole`* (a5) |
| `level-shift` | A 5 V signal into a 3.3 V pin: direct, a divider or a shifter | `mode`* (divider), `r1` (1k), `r2` (2k) |
| `pwm` | Three periods of PWM with the period and the high time marked | `duty`* (25 %), `hz` (490), `board` |
| `serial` | One serial frame: start, eight data bits lowest first, stop | `byte` (A, or a number such as 0x41), `baud` (9600) |
| `i2c` | SDA and SCL for a start, a 7-bit address, read or write, and the ack | `address` (0x27), `rw` (write or read), `ack`* (yes), `data` |
| `onewire` | The reset and presence pulses, then a byte as write slots | `byte` (0xCC), `presence`* (yes) |
| `ultrasonic` | The trigger, the bursts and the echo, with its width as a distance | `cm`* (20), `celsius` (20) |
| `bounce` | The simulator's button chattering, and the debounced line | `bounce_ms` (10), `debounce_ms`* (20) |
| `timing` | The lesson's own pins, from the simulator's pin history of a run of the lesson with its check's steps | `pins` (required), `from_ms` (0), `to_ms` (2000) |
| `wifi-join` | The board scanning, joining, getting an address from the router and giving its name | `ssid` (Home), `name` (den), `mdns` (yes: the last step, its name on the network). The signal comes from the circuit's `network.wifi` |
| `web-request` | A browser asking the board for a page | `path` (/), `host` (den.local) |
| `mqtt` | Subscribers at the broker, and a publish handed to each | `topic` (den/temp), `payload` (21.5) |
| `ble` | The board advertising, a phone connecting, writing and being notified | `name` (Den lamp), `value` (on) |
| `deep-sleep` | Current over time awake and asleep, the average and the battery life | `awake_ms`* (500), `sleep_s`* (60), `awake_ma` (80), `sleep_ua` (10), `battery_mah` (2000) |
| `cores` | Core 0 and core 1 taking turns between their tasks, or one core taking turns between all of them | `tasks` (blink sensor), `cores` (2, or 1 for the C3) |
| `pinout` | Every header pin from the board map, the lesson's pins lit and the pins to leave alone marked | `pins` (the circuit's board pins), `board` |
| `resistor-bands` | A resistor's colour bands, picked from its value: the digits, the multiplier and the tolerance | `ohms`* (10k), `bands`* (4 or 5), `tolerance` (5, or 0.05 to 10) |
| `meter` | Where the probes go: across a part on volts, in a gap in the loop on current, on a lifted leg with the power off on ohms, read from the solver | `measure`* (volts, amps or ohms), `volts`* (5), `ohms` (220), `color` (red) |
| `build-order` | A safe build in order, with the board unplugged for every change and the rails measured first | `step`* (1 to 7) |
| `mains-safety` | The mains rules as things never to do. It has no live values and shows no mains voltage | none |
| `memory-map` | Flash, SRAM and EEPROM on the Uno, and flash, SRAM, PSRAM and the settings pages on the ESP32, readable or to scale | `scale`* (readable or to-scale), `globals` (0 bytes), `board` |
| `psram-map` | The S3's internal SRAM and its PSRAM, and which one a buffer lands in | `buffer`* (153600 bytes), `psram`* (yes) |
| `supply-budget` | What every part on a supply can draw at once, against what the supply gives | `supply` (USB), `limit_ma` (500), `loads` (`Uno=50 servo=250`: each part and its mA), `count`* (1, how many of the last part) |
| `input-thresholds` | A voltage on an input against the levels the chip reads as LOW and HIGH, from the simulator's pin family | `volts`* (2.5), `board` |
| `touch` | The touch reading over time as a finger lands and lifts, against a threshold made from the start-up reading | `touched`* (yes), `threshold`* (67 %), `board` |
| `dac` | DAC values played out in time: a steady level, a triangle or a sine, as a staircase | `shape`* (steady, triangle or sine), `value`* (128, for steady), `points` (32), `step_ms` (0.5), `board` |
| `rssi` | The Wi-Fi signal against distance, 6 dB less each time the distance doubles, from the circuit's `network.wifi` reading | `metres`* (10), `at_m` (2, where that reading was taken) |
| `nvs` | Writes to Preferences filling the five 4 KB settings pages in turn, and how often each is erased | `writes`* (630) |
| `ota` | The two program slots as an update arrives, the boot note changes, and the new program is kept or rolled back | `step`* (1 to 5), `confirms`* (yes) |
| `gatt` | The board's Bluetooth LE services and characteristics, with what a phone may do with each, from a run of the lesson | none |
| `spi` | One byte of the lesson's run on SCK, MOSI, MISO and CS, from the simulator's pin history | `byte` (1), `from_ms` (0), `to_ms` (2000), `cs` (the board's CS pin) |
| `ws2812` | One LED's 24 bits from a frame of the lesson's run, green, red and blue, with the frame's colours | `frame` (1), `led` (1), `pin` (the strip's data pin), `from_ms` (0), `to_ms` (2000) |

A `timing` scene's pins must be board pins the lesson's circuit wires, or the board's own LED pin. A `timing`, `spi`, `ws2812` or `gatt` scene draws from a run of the lesson, so it needs a lesson that runs in the simulator. The simulator records the SPI hardware's clock and data lines in its pin history a bit at a time, and every frame of LED colours a sketch sends, so an `spi` scene draws the byte it names with the chip select round it, and a `ws2812` scene the frame it names. Every number a scene shows comes from the simulator or from a datasheet value the lesson cites: write the figure in the text beside the scene. `lesson_check` and the tests check every scene line: its kind, each name and value, its pins on the lesson's board, and that it draws. `omni learn scene` lists the kinds, `omni learn scene --lesson uno-06` shows what a lesson's scenes draw, and `omni learn trace uno-02 --pins D9` prints the pin history a timing scene draws. `--from-us` and `--to-us` give a window under a millisecond, `--spi 2` zooms on the second SPI byte, `--frames` lists the LED frames and `--ble` gives the GATT table. `tool/lesson_scenes.dart` prints every scene the lessons place with what it draws, running the lesson for the ones drawn from a run.

Beside the scenes, the app draws from the lesson on its own: the breadboard and schematic in Wire, a numbered picture for each wiring step that draws only the wires of steps 1 to n, the circuit as built so far, and in Code a tap on an explained block lights the pins it uses on the lesson's circuit.

## Checks

A check runs the same way for a lesson (against `sketch.hex`) and an exercise (against `answer.hex`). In the simulator it builds the circuit, loads the program, runs for `run_ms` of simulated time, does the `steps`, and then judges what happened. On the real board, `omni learn verify --port` reads the serial port for the same checks, and asks the learner for a meter reading or for what they saw.

| Key | For | What it is |
| --- | --- | --- |
| `kind` | all | `serial`, `plot`, `meter`, `pin`, `web`, `mqtt`, `display` or `manual`. |
| `run_ms` | all | How long the simulator runs, 1 to 90000. Default 3000. |
| `baud` | all | The sketch's serial speed, for the real board. Default 9600. |
| `steps` | all | What happens to the circuit during the run, below. |
| `prompt` | all | What the learner does or looks for on the real board. Required for `meter`, `pin` and `manual`. |
| `allow_problems` | all | Wiring problem codes the circuit is meant to show, such as `led_overcurrent` in a lesson about burning an LED. Any other danger the simulator finds fails the check. `open_pin` lets an exercise's circuit leave a pin unconnected on purpose, as a fault to find (the far half of a split rail); otherwise an unconnected pin is a mistake in the file. |
| `lines` | serial | The lines the sketch must print, in order. Other lines may come between them. A line matches when it is the same text once both are trimmed. A line written `/.../` is a pattern that must match the whole line, such as `/Free RAM: \d+ bytes/`. |
| `value` | plot | The value's name, as the plotter reads it: `volts` in `volts: 3.31` or `volts=3.31`, or its place (`1`, `2`) in a line of plain numbers such as `3.31,512`. |
| `min`, `max` | plot, meter | The range the value must be in, inclusive. |
| `samples` | plot | How many values must arrive. Every one must be in range. Default 1. |
| `measure` | meter | `volts` or `current_ma`. |
| `between` | meter volts | Two pins, red probe first: `[r1.b, board.GND]`. |
| `through` | meter current | A resistor, LED, diode or motor. |
| `at_ms` | meter | When the simulator reads the meter. Default: at the end of the run. |
| `expect` | pin | What the pins do, below. |
| `url` | web | What the simulated browser fetches from the board: a path such as `/`, or `http://garden.local/api`. |
| `at_ms` | web, display | web: when the browser fetches, half way through the run by default. display: when the display is read, at the end by default. |
| `status` | web | The status the board must answer with. Default 200. |
| `contains` | web, mqtt, display | web: text the page must hold. mqtt: the payloads the board must publish, in order. display: text the display must show. Each is plain text or a `/pattern/`. |
| `topic` | mqtt | The topic the board publishes on, with `+` and `#` allowed. The circuit needs `network.mqtt`. |
| `samples` | mqtt | How many messages must arrive on the topic. Default 1. |
| `part` | display | The `ssd1306` OLED or the `lcd1602_i2c` that must show `contains`. An OLED's text is found in the 5x7 font at sizes 1 to 3, anywhere on the screen. |

`web` and `mqtt` checks need a board with Wi-Fi, which runs on the interpreter, and a `network` in the circuit (packages/omniden_sim/FORMAT.md, Network).

`manual` is ticked by the learner with `omni learn done`. It never passes on its own.

### Steps

Each step happens at `at_ms` of simulated time, in time order, before `run_ms`:

```yaml
steps:
  - {at_ms: 500, press: btn}                            # hold a button down
  - {at_ms: 900, release: btn}                          # let it go
  - {at_ms: 1000, send: "on\n"}                         # type on the serial monitor
  - {at_ms: 1500, set: pot, control: position, value: 0.8}   # move a control
  - {at_ms: 2000, reset: true}                          # press the reset button
  - {at_ms: 2500, set: pad, control: touched, value: true}   # touch a touch pad
  - {at_ms: 2600, set: bt, control: send, value: "on\n"}    # the phone sends over Bluetooth serial
  - {at_ms: 3000, fetch: /api/status}                   # the browser opens a page on the board
  - {at_ms: 3500, publish: den/cmd, value: "on"}        # publish to the board over MQTT
```

A `set` value is a number, true or false, or text for a text control such as the HC-05's `send`. The part names a part in the circuit, and the control one it has (FORMAT.md of the simulator lists each part's controls). After a reset the program starts again, the EEPROM keeps what it held, and the check keeps everything printed before it, so a serial check can expect lines from both runs. Times stay on one timeline across a reset.

### Pin expectations

Each entry names a board pin as the board prints it (`D9`, `A0`) and either a level at a time or what the pin does over a window:

```yaml
expect:
  - {pin: D9, at_ms: 700, level: high}                       # the level at 700 ms
  - {pin: D9, from_ms: 0, to_ms: 2000, edges: {min: 3, max: 3}}    # rising edges
  - {pin: D5, from_ms: 500, to_ms: 1500, duty: {min: 0.2, max: 0.3}}  # share of time high
  - {pin: D8, from_ms: 0, to_ms: 1000, hz: {min: 430, max: 450}}    # rising edges a second
```

Pick times well clear of an edge: a level 100 ms after a press, not 1 ms.

## exercise.yaml

```yaml
title: Light it while the button is up
task: What to change, in one or two sentences.
hint: A nudge that does not give the answer away.
check: {kind: pin, ...}     # the same format as the lesson's check
```

The answer sketch in `answer/answer.ino` must pass the check. An exercise that changes the wiring has its own `circuit.yaml`; otherwise it uses the lesson's.

## The quiz

```yaml
quiz:
  - question: With INPUT_PULLUP, what does digitalRead return while the button is held?
    choices: [HIGH, LOW, It changes at random]
    answer: 1               # the index of the right choice, from 0
    why: One sentence on why that choice is right.
```

Two to five choices each, and exactly three questions.

## Writing rules

- Plain words. Explain each technical word the first time it appears.
- Every number is worked out and right: show the Ohm's law sum, round the way a meter would read, and keep inside the part's ratings (an Uno pin is rated 20 mA, 40 mA at most).
- A safety note wherever a step can hurt a person or a part: mains, a 5 V signal into a 3.3 V pin, a motor or relay coil on a bare pin, a battery shorted.
- No product, shop, app or website names. Omni Den is the only one.
- The circuit uses only parts the simulator models. When a lesson needs one it lacks, list it under `needs` and keep the rest of the circuit.
- A DIP chip, such as the 74HC595, straddles the centre channel: one row of pins in row e and the other in row f, so no two of its pins share a strip. `lesson_check` fails any that does not, in a lesson's circuit or an exercise's. A chip's 100 nF capacitor sits right beside its power pins.
- The sketch compiles for the lesson's board, and its check passes in the simulator.

## Checking your work

From `packages/omniden_engine`:

```sh
dart run tool/lesson_hex.dart --only uno/06      # compile the sketches
dart run tool/lesson_check.dart --only uno/06    # validate and run every check
dart run tool/embed_lessons.dart                  # embed them in the engine
```

On a board that runs on the interpreter, `lesson_check` also runs each exercise's check against the lesson's own sketch, which must fail it, so no exercise passes without the learner's change.
