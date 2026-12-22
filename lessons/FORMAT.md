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

The file starts with YAML front matter between two `---` lines, then the seven sections as `##` headings, in this order and each once: `Learn`, `Wire`, `Code`, `Simulate`, `Build`, `Try it`, `Done`. Use `###` and below inside a section. No text comes before `## Learn`.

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
- The sketch compiles for the lesson's board, and its check passes in the simulator.

## Checking your work

From `packages/omniden_engine`:

```sh
dart run tool/lesson_hex.dart --only uno/06      # compile the sketches
dart run tool/lesson_check.dart --only uno/06    # validate and run every check
dart run tool/embed_lessons.dart                  # embed them in the engine
```

On a board that runs on the interpreter, `lesson_check` also runs each exercise's check against the lesson's own sketch, which must fail it, so no exercise passes without the learner's change.
