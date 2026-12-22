# Learn Electronics with a Simulator in Every Lesson

> Status: approved, 2026-12-07. Extends the lessons in home-make-run-design.md with courses for every main microcontroller and a simulator. The decisions are settled at the end.

## Problem

The Make tab plans lessons that need the real board and parts on the desk. A learner without the part yet, on a train, or about to wire something that could damage a board has nothing to try first. The samples have the same gap: the code and the wiring are there, but nothing shows what the code does until it is flashed. The lessons also cover only the Uno and the ESP32 family, while learners meet the Pico, the ESP8266 and STM32 boards too.

## Requirements

1. A learner can go from no knowledge to building an Omni Den device on any of the main microcontrollers, through courses in a fixed order, each lesson in the same sections.
2. Every lesson and every sample has a simulator block: run the code, press buttons, turn knobs, see LEDs, displays and the serial monitor, with no hardware.
3. The simulator runs the same program the real board would, wherever that is possible, and says plainly where it is an approximation.
4. The simulator catches wiring mistakes that damage parts or boards (an LED with no resistor, 5 V into a 3.3 V pin, a short, a motor straight on a pin) and explains them before any real wiring.
5. Lessons, simulation and checks work offline on a phone for the shipped code, and editing code works wherever a compiler is reachable.
6. Every lesson diagram is drawn by the app from the same board and part models the simulator uses, so a picture never disagrees with the wiring.

## Courses

### Tracks and order

```mermaid
flowchart LR
  F["Foundations"] --> U["Uno and Nano"]
  U --> E["ESP32 family"]
  U --> P["Pico W and Pico 2 W"]
  U --> S["STM32"]
  E --> PA["Every part, in depth"]
  P --> PA
  S --> PA
  PA --> O["Into Omni Den"]
  O --> C["Capstone builds"]
```

Foundations and the Uno come first for everyone. After that a learner picks any board track, because each track repeats the basics on its own board briefly and then teaches what is new on that chip. The parts track and the Omni Den track work on any board the learner has.

| Track | Lessons | What is new on this board | Status |
| --- | --- | --- | --- |
| Foundations | 9 | Electricity, the breadboard, Ohm's law, resistor codes, the multimeter, 3.3 V and 5 V, reading a datasheet, mains safety, building and checking a circuit well | Written, every check runs in the simulator |
| Uno and Nano | 21 | Pins, PWM, analog input, serial, buttons and debouncing, timing with millis, arrays, functions, interrupts, EEPROM, I2C, SPI, libraries, low memory, powering servos and motors safely | Written, every check runs in the simulator |
| ESP32 | 14 | The pins to leave alone, PWM with LEDC, analog input with attenuation, touch pins, the DAC, Wi-Fi, a web page on the board, MQTT, Bluetooth LE, two cores and tasks, deep sleep, preferences in flash, wireless updates, a sensor station | Written, esp32-01 to esp32-14, every check runs on the interpreter |
| ESP32-S3 and ESP32-C3 | 6 | Native USB, PSRAM, the RGB LED, the C3's RISC-V core and its pin limits, the S3's touch pins, choosing between the chips | Written, esp32_s3_c3-01 to esp32_s3_c3-06, every check runs on the interpreter |
| ESP8266 | 4 | Its single analog pin, boot pins, the ESP-01's two GPIOs, Wi-Fi on a tiny board | Planned |
| Pico W and Pico 2 W | 10 | 3.3 V logic, PIO state machines, two cores, the Wi-Fi chip, UF2 and BOOTSEL, the Pico 2's security and RISC-V mode | Planned |
| STM32 | 8 | Registers before libraries, clocks, timers and input capture, DMA, the debugger, the Blue Pill's USB | Planned |
| Every part, in depth | 24 | One lesson per part in the kit and the common sensors: motion, NFC, LCD, OLED, LED strips, relays, optocouplers, the buck converter, the GSM modem, Bluetooth serial, temperature and humidity, distance, IR, servo and stepper | Planned |
| Into Omni Den | 8 | The board firmware, adding a part, signed commands, automations from parts, wireless updates, battery boards | Planned |
| Capstone builds | 6 | The door hub, the away alarm, the desk panel, a smart switch, a weather station, a plant waterer | Planned |

That is 110 lessons. The 43 in `projects/hardware/learning-plan.md` map onto the Foundations, Uno, ESP32, parts and Omni Den tracks unchanged, and keep their numbers, so lessons already done stay done. The plan's ESP32 lessons 20 to 33 keep their order: 20 and 22 to 31 are esp32-01 to esp32-13 (lesson 21, the safe pins, is part of esp32-01, which covers both, and the DAC, preferences and sensor station lessons are new), and 32 and 33 are esp32_s3_c3-01 and -02. The plan's lesson 26 sent UDP messages; esp32-07 serves a web page instead, because the simulated network has a web browser and no UDP. Each ESP track builds on the Uno track.

### The sections of a lesson

Every lesson has the same seven sections, in this order:

1. **Learn:** the idea in a few short paragraphs with diagrams. In front: the goal, the parts with have or missing, and a safety note where one applies. Collapsed: the deeper idea, the datasheet section to read, and the history of the idea when it helps.
2. **Wire:** the breadboard view and the schematic side by side, every wire lit in order, with plain lines such as "LED long leg -> resistor -> pin 9".
3. **Code:** the sketch with each block explained beside it, and the lines that matter highlighted.
4. **Simulate:** the simulator block with this lesson's circuit, running the code. The lesson's check runs here first.
5. **Build:** flash the real board and watch the same check pass on hardware. Skipped when the learner has no board yet, and offered again later.
6. **Try it:** two or three exercises, each with a hint, a check and an answer, run in the simulator or on the board.
7. **Done:** what was learned, a three-question quiz, and Next. When the part is an Omni Den device, "Add this to your home".

### Good practices across the courses

The courses teach the habits of real building beside the theory. A habit sits in the lesson where a learner first needs it, as a short "Good practice" list in front in the Learn section, and the Foundations track closes with a lesson on building and checking any circuit well. The table lists every practice a beginner to intermediate maker needs, where the Foundations and Uno tracks teach it, and the later track that takes it on when it belongs to hardware those tracks do not use.

| Practice | Where it is taught | Status |
| --- | --- | --- |
| Five holes with one number on one side are one strip, and nothing joins across the centre channel | foundations-02 Learn and Simulate | Taught |
| Rails run the length of the board, and many full-size boards split them in the middle: check with the meter or bridge the split | foundations-02 Learn and Build, exercise 3 in the simulator | Taught |
| A part with both legs in one strip of five is shorted out | foundations-02 exercise 1 | Taught |
| Red + rail and blue - rail | foundations-02 Good practice | Taught |
| One rail pair per supply, 3.3 V and 5 V on separate labelled pairs | foundations-02 and foundations-06 Good practice | Taught |
| Join the top and bottom ground rails so every part shares one ground | foundations-02 Good practice | Taught |
| Power the rails only from the board's 5V or 3V3 pin and a GND pin | foundations-02 Good practice | Taught |
| Wire colours: red for power, black or blue for ground, other colours for signals | foundations-02 Good practice | Taught |
| Short flat wires routed round parts, not over them | foundations-02 Good practice | Taught |
| A chip straddles the centre channel | foundations-02 Learn and Good practice, uno-20 Good practice | Taught |
| Resistor and LED legs trimmed and fully seated | foundations-02 Good practice | Taught |
| The LED's long leg is + | foundations-01 Learn, foundations-02 and uno-02 Good practice | Taught |
| A resistor for every LED | foundations-01 Learn, uno-02 safety and Good practice | Taught |
| Current per pin and per group of pins, and for the whole chip | foundations-07 Learn and Good practice, uno-20 Good practice | Taught |
| A supply budget that adds up, and the USB port's limit | uno-21 Learn and Good practice | Taught |
| A separate supply for motors and servos, with one common ground | uno-21 Learn, Wire and quiz | Taught |
| Decoupling capacitors: 100 nF by every chip, a larger one by a servo | uno-20 and uno-21 Good practice | Taught |
| A flyback diode across every coil, and a transistor between a pin and a coil or motor | uno-12 Learn and Good practice, uno-21 Good practice | Taught |
| Mains rules | foundations-08 | Taught |
| Heat: work out the power in a part and keep it under its rating | foundations-09 Learn and exercise 1, uno-12 Good practice | Taught |
| Static: touch grounded metal and keep chips in their bag | foundations-09 Good practice | Taught |
| Power off while rewiring | foundations-02 Good practice, foundations-09 Learn | Taught |
| Check with the meter before powering, and the rails first when something fails | foundations-09 Learn and check | Taught |
| Lithium battery care: a protected cell, its own charger, never shorted or crushed, stored part charged | esp32-11 Learn, safety and Good practice, and again in Into Omni Den's battery boards lesson | Taught |
| Pull-ups and pull-downs, and no floating input | uno-06 Learn and Good practice | Taught |
| Debouncing every mechanical contact | uno-07 Learn and Good practice, uno-18 exercise 3 | Taught |
| Level shifting between 3.3 V and 5 V | foundations-06, uno-15 Learn and Good practice, esp32-01 safety, Good practice and exercise 1, esp32_s3_c3-03 Good practice | Taught |
| Short I2C wires, and pull-ups on SDA and SCL | uno-13 Good practice | Taught |
| Pin names as constants | every sketch, uno-01 Good practice | Taught |
| millis instead of delay for anything that must respond | uno-08 Learn and Good practice | Taught |
| No growing text objects on a small board: fixed arrays and text kept in flash | uno-05 and uno-19 Good practice | Taught |
| The same serial speed and line ending on both sides | uno-01 and uno-05 Good practice, uno-15 Learn | Taught |
| Checking the answer of a call that can fail | uno-13 Good practice | Taught |
| A watchdog where a sketch must never hang | named in uno-16 Good practice, taught in esp32-10 Learn, Good practice and Build (the simulator does not model the watchdog, so its lines run on the real board) | Taught |
| 3.3 V logic on every ESP pin, with no 5 V signal on one | esp32-01 safety and Good practice, esp32_s3_c3-01, -04 and -06 Good practice | Taught |
| Boot strapping pins left free, and the flash pins never used | esp32-01 Good practice and quiz, esp32-02 and esp32-04 Good practice, esp32_s3_c3-01, -04 and -05 Good practice | Taught |
| What resets a board: print the reset reason at start-up | esp32-01 Good practice and sketch | Taught |
| Wi-Fi and broker passwords kept out of the sketch | esp32-06 Learn and Good practice (the setup page), esp32-08 and esp32-12 Good practice (kept in Preferences) | Taught |
| Rejoining Wi-Fi and the broker by itself, with a growing wait | esp32-06 Learn, Good practice and check, esp32-08 and esp32-14 Good practice | Taught |
| A bulk capacitor for the radio's current bursts, and brown-out restarts | esp32-06 Good practice and The deeper idea, esp32-01 The deeper idea | Taught |
| A power budget for a battery board | esp32-11 Learn, Good practice and exercise 3, esp32-14 Good practice (the 3.3 V supply budget) | Taught |
| A board on the network stays on the home Wi-Fi, with no port forwarded to it | esp32-06, esp32-07 and esp32-13 Good practice | Taught |
| A password on every wireless update, and signed images away from home | esp32-13 Learn and Good practice | Taught |
| One change at a time | foundations-09 Learn and quiz | Taught |
| Print what you think is happening | uno-01 Good practice, foundations-09 sketch | Taught |
| A meter on every power rail first | foundations-09 Learn and Good practice | Taught |
| Divide and conquer | foundations-09 Learn and The deeper idea | Taught |
| Soldering: tinned tips and wires, heat-shrink, strain relief | Every part, in depth, a soldering lesson before the first soldered part | Later track |
| Labelling wires and rails | foundations-02 and foundations-09 Good practice | Taught |
| Numbered versions of a sketch | uno-01 and foundations-09 Good practice, and `omni learn export` writes numbered folders | Taught |
| Notes and photos of the wiring | foundations-09 Good practice and Build | Taught |

The later tracks pick up the practices that belong to their hardware:

- **ESP32 family:** the watchdog and what resets a board, the 3.3 V logic on every pin, a bulk capacitor for the current peaks of Wi-Fi, and the boot strapping pins left free. All taught now, with lithium battery care and the power budget, as the table shows.
- **Pico W and Pico 2 W:** 3.3 V only on every pin, with no 5 V input anywhere, and the same bulk capacitor for the radio.
- **Every part, in depth:** a soldering lesson (a tinned tip, tinned wires, heat-shrink over every joint, strain relief where a wire leaves a board), crimped connectors for anything that is unplugged often, and pull-up sizing on a longer I2C bus.
- **Into Omni Den:** lithium battery care on the battery boards (a protected cell, its own charger, a fuse, storage part charged), and an enclosure that keeps mains wiring apart.
- **Capstone builds:** a fuse on every supply, strain relief and labels on every cable that leaves the box, and the notes and photos kept with the project.

### Diagrams and illustrations

No lesson ships a bitmap of a circuit. Each lesson declares its circuit once: the board, the parts, and the nets. The app draws everything from that:

- the breadboard view, from the board maps and part footprints
- the schematic, with standard symbols laid out by a small automatic placer
- pin callouts on the board picture
- timing diagrams for PWM, serial frames, I2C and the ultrasonic echo, drawn live from the simulator's own pin history
- concept diagrams (current through a loop, a voltage divider, a pull-up) as small animated vector scenes with labelled values that follow the simulator

The simulator reads the same circuit, so the picture, the wiring and the running circuit are one model.

A lesson places the concept diagrams, timing diagrams, protocol scenes and pinout cards with a `### Scene:` line where the drawing goes, with its values (lessons/FORMAT.md, Scenes). Forty-two kinds are built. The circuit ideas (a loop, Ohm's law, a divider, a pull-up or pull-down, an LED and its resistor, PWM and brightness, an ADC, a transistor, a relay, a capacitor charging, a breadboard's strips and split rails, and 3.3 V against 5 V) are solved by the simulator's own DC solver, with controls whose values the labels follow. The timings (PWM, a serial frame, an I2C start, address and ack, one-wire reset and bits, an ultrasonic echo, and a button's bounce with its debounced line) come from the part models' numbers, the bounce from a run of the simulator's button, and a `timing` scene draws the lesson's own pins from the pin history of a run of the lesson. The systems (joining Wi-Fi, a page from the board, MQTT, Bluetooth LE, deep sleep with its current and battery life, and two cores) are sequences and timelines, and a pinout card lights the lesson's pins on the board map and marks the boot and flash pins. The parts and the bench have resistor colour bands picked from the value, the meter's probes for volts, amps and ohms on the solver's loop, a safe build order, mains safety as do-nots with no live values, a supply budget against the supply's limit, and input thresholds from the simulator's pin families. The memories are maps of the Uno's flash, SRAM and EEPROM and the ESP32's flash, SRAM, PSRAM and settings pages, the S3's PSRAM and where a buffer lands, the settings pages filling in turn, and the update slots with a rollback. Touch over time, a DAC waveform and the Wi-Fi signal against distance are curves from the simulator's touch, DAC and network numbers. Three scenes draw the lesson's own run: `spi` from the SPI hardware's clock and data lines, which the simulator now records in its pin history a bit at a time, `ws2812` from the frames of LED colours a sketch sends, and `gatt` from the board's Bluetooth LE table. `learn.trace` takes windows under a millisecond (`from_us`, `to_us`), zooms on an SPI byte (`spi`), and adds the LED frames (`frames`) and the GATT table (`ble`). Every number a scene shows is the simulator's or a datasheet value its lesson cites. Each scene plays once for a few seconds and rests on its still, with Play to run it again, draws only the still when the device asks for reduced motion, grows with the text size, and gives a screen reader one sentence with its values. In Wire each step's picture carries its number and draws only the wires of steps 1 to n, the circuit as built so far, and in Code a tap on an explained block lights the pins it works on the lesson's circuit.

## The simulator

### What the learner sees

The simulator block sits inside the lesson and inside every sample. Full screen, it adds:

- **The board and breadboard,** with the parts live: LEDs glow by current, the LCD shows its characters, the servo arm turns, the strip shows its colours, the buzzer plays through the speaker.
- **Controls on every input part:** tap a button, drag a knob or a light level, set a temperature, move a hand in front of the motion or distance sensor, press a key on the IR remote.
- **Run, pause, step, reset and speed,** with the simulated time shown.
- **The serial monitor and plotter,** the same ones the real board uses.
- **A logic view** of chosen pins, and a meter probe to read a voltage or current anywhere.
- **Problems,** listed with the wire or part lit: "This LED has no resistor: about 80 mA, it will burn out and may damage pin 9."
- **Edit and run,** where a compiler is reachable.

### How code runs

| Tier | Boards | What runs | Accuracy |
| --- | --- | --- | --- |
| 1 | Uno, Nano, Pico W | The real compiled program on a full chip model | Cycle-counted on the Uno, instruction-level on the Pico |
| 2 | STM32 Blue Pill and Nucleo, Pico 2 W | The real compiled program on a chip model written from the reference manuals | Instruction-level |
| 3 | ESP32, ESP32-S3, ESP32-C3, ESP8266, and Wi-Fi on every board | The sketch compiled for a simulator board, run on a small RISC-V core, with the board library calls answered by the simulator | Exact C behaviour, approximate timing, simulated Wi-Fi |

Tier 3 is labelled in the simulator: "Runs your code, not the real chip. Timing and Wi-Fi are simulated." Every lesson on those boards is also checked on the real board before it ships.

Code reaches the simulator three ways:

1. **Shipped code** (every lesson, exercise answer and sample) is compiled in the release workflow for every board it names and bundled, so it runs offline on every platform.
2. **Edited code** is compiled by arduino-cli on the computer, or on the hub when the phone is connected to it, through the hub's existing command channel. No new listener is added.
3. **Edited code offline on a phone** runs on an interpreter for the boards' C++ that keeps each board's integer widths (a 16-bit `int` on the Uno), so a learner can edit and run any lesson with no hub and no network. It ships with the first courses.

### One shared layer

All three tiers drive the same layer, so a part or a check is written once and works on every board:

- **Pins** with their drive state (high, low, floating, pulled up or down) and current limits.
- **Buses** at transaction level: I2C, SPI, UART and one-wire.
- **Simulated time,** with idle time skipped when the program waits.
- **Part models,** each one a small state machine on pins and buses.
- **The electrical solver:** nets of only digital pins resolve digitally. A net with analog parts (resistors, LEDs, knobs, light sensors, dividers) gets a small DC solve, with each pin as a source behind its output resistance and each LED as a piecewise diode. It re-solves only when something changes.

### Parts, first set

LED, RGB LED, button, slide switch, knob, light sensor, buzzer, servo, 16x2 LCD with its I2C backpack, small OLED, 7-segment display, LED strip, DHT22, DS18B20, BME280, ultrasonic distance, PIR motion, relay, optocoupler, IR receiver and remote, NFC reader with cards, accelerometer, keypad, rotary encoder, joystick, stepper with its driver, DC motor with its driver, and the GSM modem with a fake network. The part list grows with the parts track, and each new part needs its model before its lesson ships.

### Electrical checks

- LED and pin over-current, from the solve
- over-voltage on a 3.3 V pin, and a 5 V part on a 3.3 V board without a level shift
- a short from a driven pin or from the supply
- a floating input that has no pull-up or pull-down
- a motor, relay coil or buzzer driven straight from a pin with no transistor or driver
- a relay coil with no flyback diode
- reading or writing a pin the board does not have, or a boot strapping pin used as an output

Each check explains the physics in one line and points at the lesson that teaches it.

### Simulated boards in the home

A simulated board can join the home as a device, the way the engine's virtual board already does in tests. A learner can build an automation against a simulated motion sensor and a simulated relay, then swap in the real board without changing the automation.

## The workbench

Lessons and samples give a fixed circuit. The workbench is the Workbench section of the Make tab, where a maker builds any circuit: place the board and parts, wire them, write the code, run it with instruments on it, and flash the real board once it works. Every lesson and sample opens in it, so a learner can change a lesson's circuit as easily as its code.

Projects, which hold a build's plan, parts, tests and log around one circuit, the perfboard, stripboard and printed board views of that circuit, and the workbench's fuller editing tools (history, versions, selecting, arranging, snapping, notes and blocks) are designed in projects-and-pcb-design.md.

No tool available today does all of this on a phone. The strongest editors run only in a desktop browser and are mostly digital. The strongest analog tools have weak breadboards and no real microcontroller code. The phone tools compile on a server, and their instruments show fixed signals rather than probing the learner's circuit. The workbench keeps what Omni Den already does better (the real compiled program, true currents, explained wiring checks, offline editing, flashing from the same app) and adds the editor and the instruments.

### One document, two views

The workbench edits one document, an extension of the circuit file. Each part has a position and rotation on a 0.1 inch grid or a seat in breadboard holes, and each wire has two ends (a pin or a hole), its bend points and a colour. The nets are worked out from the wire ends and the breadboard strips, so the drawing and the electrical model can never disagree. Lesson files keep their nets and layout hints and load into the same document. The new keys only add to the format, so an existing file reads the same and the format stays at version 1.

The schematic view stays drawn from the document. Tapping a symbol selects the same part on the breadboard. Editing in the schematic comes later, since learners wire breadboards.

Every edit is a command with an exact undo, behind one core API that the app and the `omni sim` CLI both call. A circuit can be built, run, checked and flashed from the CLI as well as the screen. The document saves itself after every edit, so a crash or a back press loses nothing.

A circuit also comes in from, and goes out to, the diagram.json format online simulators use (`sim.import`, `sim.export`, `omni sim import FILE`, `omni sim export ID --format diagram`, and Import a circuit and Export as diagram.json in the workbench menu). The import says in one sheet what it could not carry over before the circuit opens, a part with no model yet stays on the bench as a placeholder that is written back as it came, and what the learner has not changed exports exactly as it was imported. The mapping and what is approximate are in `packages/omniden_sim/FORMAT.md` under diagram.json.

### Editing by touch and by mouse

The most common complaint about every circuit editor is wiring that fights the finger, followed by connections that look made but are not. One rule answers both: every change to the circuit is something the person meant, and they can see it before it lands. A drag that was meant as a pan never moves a wire end, a tap that was meant to let go never starts a wire, and a wire end only moves from its own handle.

A walk through the bench on a phone, by touch, found where the old gestures broke that rule. A tap on any free hole started a wire, so letting go of a selection on the breadboard started one instead. The next tap on empty space, meant to let go again, then added a bend, and a tap on a pin landed a wire nobody asked for. A tap on a wire where it crossed the breadboard started a new wire from the hole under it rather than selecting it. A drag that began within a finger's reach of a pin moved that pin's part, so panning near a part moved it across the board. A wire end could not be moved at all, a two-finger twist turned the selected part while the person was only zooming, an undo said nothing about what it took away, and a wiring change while the circuit ran restarted it from the beginning without a word.

- **Two tools, Move and Wire:** a two-part switch sits under the bench, above its bar, always in view and always saying which tool is on. Move is the default. In Move a tap selects a part, a wire or the board, a drag on a part moves it, and a drag anywhere else pans. In Wire a tap on a pin or a free hole starts a wire and every drag pans, so a finger never moves a part while wiring. The bar says what a tap does in the tool that is on. Two plainly named tools were chosen over one mode that guesses from where the finger lands, because a guess is what went wrong: on a breadboard almost every point is within reach of a hole or a pin, so a single mode cannot tell "start a wire" from "let go" or "pan". A switch also tests well on touch, since each gesture has one meaning per tool and nothing depends on timing.
- **Place:** tap a part in the library sheet to drop it in the middle of the view, already selected, or drag it out of the sheet. The library is searchable and grouped by kind. Each tile, and the label on a part drawn as a plain module, shows the part's short name from the simulator's part data (`HC-05`, `Temp probe`), whole at 200 % text, and the tooltip and the screen reader give the full name.
- **Move a part:** in Move, drag a part, the board included. A drag starts only after a small dead zone, so a tap is never a move. Pins snap to the nearest free hole within half a hole pitch, and the strips its legs would land in light up during the drag. Wires on its pins stay on them and follow it. A wire whose end sits in a breadboard hole stays in that hole, as a jumper does on a real board.
- **New wires:** a wire starts only from an explicit action, either the Wire tool or Start a wire here in a pin's long-press menu, which turns the Wire tool on. Never from a drag on empty space or a part. Tap the target to finish it. Taps in between add bends, tapping the last bend again removes it, and back or Escape cancels. The finger never has to stay down. While a finger is down on a pin or a hole, it is ringed and a line at the top of the bench says what lifting there would do: where the wire would start, or what its end would join. A finger held still as long as it likes still lands as a tap, and a finger that moves past the dead zone pans instead, and nothing is made.
- **Move a wire end:** in Move, tap a wire to select it. A large handle, 48 dp to the finger, appears on each end and a smaller one on each bend. Dragging an end handle draws the wire to the pin or free hole it would land on, rings it, and says what it would join. The change lands on lift onto a free hole or a pin. Lifted over nothing, or back on its own hole, the end goes back where it was. A bend handle drags the bend on the grid. Dragging along the selected wire moves the whole wire by whole holes: its ends in holes and its bends move, its ends on pins stay, and where an end has no free hole it says so and lifting puts the wire back. An unselected wire never moves, so a drag across one pans.
- **Feedback while dragging:** the pin or hole a drag or a press would land on is ringed, and a line at the top of the bench names the pins already joined there. Before a wire lands where it would join a supply to ground, or two supplies, the ring turns red and the line says it makes a short. It warns as well when the wire would join two board pins, or two nets that were apart. A short still lands when lifted, as it was shown and meant, and the message that follows offers Undo. The checks come from the bench document, the same place as the wiring notes.
- **Hit areas:** every pin, hole and handle answers within at least 48 dp. When the zoom makes holes closer than that, the hole nearest the finger wins, and a magnifier above the finger shows which one is lit. A wire right under the finger wins over the part it runs past, so a tap on a wire selects the wire and not the part.
- **Seated or open:** a seated pin shows a green ring and an open one a red ring. A near miss stays open, never "almost connected".
- **What is joined:** each five-hole strip is drawn as one group and each rail as one long strip under its red + or blue - stripe, and the centre channel as a gap. A full board's rails are split in the middle or run end to end, as the learner's own board does (`rails` in the circuit file, split by default), and a split shows as a gap in the rail and its stripe. Touching or pointing at a hole, a pin or a wire end lights every hole joined to it across the whole net, a part being placed lights the strips its legs land in, and Show connections tints each net in a colour of its own, the supplies in the colours of their wires.
- **Wiring notes:** habits that work but invite a mistake get a gentle note with its one-line reason and the lesson that teaches it: the supply on a blue rail or ground on a red one, both sides' rails used without being joined, 5 V and 3.3 V on one pair of rails, a red wire on ground or a black one on the supply, and a powered part with no ground. A part that relies on power crossing an unbridged split is a warning, as it does not work as wired.
- **Leads:** each part's legs land as the real part's do: a resistor or diode 0.4 inch apart, an LED's one hole apart with the long leg marked +, a tactile button's 0.2 inch, a 12 mm buzzer's 0.3 inch, and module headers at 0.1 inch.
- **Wire colours:** a new wire is black for ground, red for the supply, and otherwise the next colour of a fixed set. A colour strip on the selection bar changes it.
- **Select and the menu:** a long press opens the menu of what it is on. A part's has rotate, flip, duplicate, copy, properties and delete, and on a pin also Start a wire here. A wire's has its colours, Add a bend here, Take out the bends and delete. The selection bar shows the same actions. A long press and drag on empty space selects a box of parts. Copy and paste carry the wires between the copied parts.
- **View:** two fingers pan and pinch zooms, and never edit. A second finger put down mid-drag puts the part, the wire end or the held button back as it was, then pans and zooms. Turning a part is the Rotate button or the R key, not a twist. A pan or a pinch builds nothing again: the board, the parts and the wires are each drawn once and moved as a whole by the view, and only the marks over them (pin rings, the selection, handles) are painted again.
- **Undo:** each edit is one step, a moved wire end included. Undo and redo say what they took away or put back ("Undid moving Resistor 1", "Undid moving the wire from board pin D9 to hole a10"), with the other one beside it as the message's action.
- **While it runs:** a new value applies live and the run goes on, and so does a move that keeps every pin on the same net. An edit that changes what is joined (a wire, a moved end, a part added, removed or moved to other strips, an undo of any of those) stops the run, and a line over the bench says the wiring changed, with Restart with changes, which runs the new circuit from the start. Run does the same. The new circuit never starts on its own behind the learner's back.
- **Values:** typed with SI prefixes (4k7, 100n), with a slider and times-ten and divide-by-ten buttons, and changeable while the circuit runs.
- **Mouse and keyboard:** the same two tools. W picks Wire, M or V picks Move, and Escape steps back one thing at a time: the wire half drawn, then the Wire tool, then the selection. In Wire, the pointer over a pin or hole rings it and says what a click there would do before the click. A drag on a handle moves a wire end as a finger does, a right click opens the menu, the wheel pans and with Ctrl or Command zooms. Rotate, flip, duplicate, delete, arrows, undo and redo, copy and paste, and zoom have keys too.
- **Screen reader:** pick a pin, then pick the target from a list of free pins and holes, and hear the result in the circuit description the simulator already speaks. The description says which tool is on, and each tool change, wire and moved end is announced.

### Layers

Layers lists everything on the bench so a learner can try things without taking the circuit apart: the board, the breadboard, each part, and each wire under the net it is on, named by what that net joins ("5V", "GND", "D9 to LED 1"). It opens from the bench bar or its More menu, as a panel beside the bench on a wide screen and under it on a phone, the way the parts library does. A list of more than eight items gets a search box.

- **Select:** tapping a row selects the item and brings it into view, and selecting on the bench lights its row.
- **Hide:** a hidden item is drawn faint and does not answer a tap on the bench, so the rest is easier to work on. It is still in the circuit and still simulated. Faint was chosen over not drawing it at all, so nothing invisible ever holds a hole.
- **Lock:** a locked item cannot be moved, turned, flipped, seated or rewired. A drag on it looks around instead and says it is locked. Deleting still works, as it is explicit and has Undo.
- **Turn off:** a part or wire turned off stays in the document, drawn faint and dashed, but joins nothing. It is out of the worked-out nets and out of the run, so the learner sees what the circuit does without it, then turns it back on. Turning something off changes what is joined, so it follows the running rule above: the run stops and offers Restart with changes. The board and the breadboard hide and lock but are never turned off.
- **Rename, duplicate and delete:** from a row's menu. A wire can carry a name of its own. Delete shows Undo.
- **Drawing order:** a drag on a row's handle moves it in the drawing order, top of the list in front, with Bring to front and Send to back in the menu as the visible way to do the same.
- **Groups:** items selected together go in a group from a row's menu, such as a sensor and its resistor. Tapping one selects the group, a drag moves it as one, and the group's own row hides, locks, turns off or ungroups all of it.
- **For all:** Show all, Hide wires, Unlock all and Turn all on.
- **Add:** Add a part opens the library, and Add a wire turns the Wire tool on.

These are document state, kept in the circuit file as the `hidden`, `locked`, `disabled` and `group` keys (FORMAT.md, Layers), so they survive saving, opening the file again, a backup and a copy. Every change is an edit with one undo, and each has an `omni sim` verb: hide, unhide, lock, unlock, disable, enable, group, ungroup and order. Showing a hidden item again is `unhide`, because `omni sim show` already prints a circuit.

### Code beside the circuit

The workbench has a code pane with syntax colouring and errors shown on their lines. Run builds the code exactly where a compiler is reachable (arduino-cli on a computer, or the hub for a phone) and runs it on the chip model. Offline on a phone the interpreter runs it, and the pane says which of the two is running. The program that ran in the simulator is the one that gets flashed.

Built so far: Edit the code, in the bench's More menu and in the tools under the instruments, opens the sketch editor with syntax colouring on the circuit's code, or a short starter sketch on a circuit with none, and Done runs it at once on the interpreter, on any board. Code that does not compile or stops on an error shows a banner over the bench with its line and Edit the code, and the tools show the sketch with that line marked. A program keeps its source beside its compiled form, so a sample or a lesson picked on an Uno runs compiled there and as source on an ESP32: the board picks. The board picker offers every board the simulator has, each saying how it runs code. The exact build where a compiler is reachable is still to come.

### Parts as data

A part is a data file plus, only where it speaks a protocol, a small model. The file gives the name, search words, pins with their places on the artwork, typed properties with ranges and units, the controls, the breadboard artwork and schematic symbol, an electrical stamp made of solver primitives (resistor, switch, diode, source, capacitor, inductor, transistor), and the checks that apply. A module's pull-up, a thermistor divider or a relay coil is then pure data. A display, a sensor with a timing protocol or an LED strip keeps a model on the shared pin and bus layer, so it works on every board tier.

The fourteen parts that exist move to this format with their tests unchanged. Twenty more follow first: transistor, capacitor, 7-segment display, OLED, LED strip, keypad, rotary encoder, motion sensor, IR receiver and remote, motor driver, stepper with its driver, accelerometer, BME280, DS18B20, slide switch, thermistor, photodiode, Zener diode, voltage regulator and the colour TFT. Part artwork starts from an MIT-licensed open collection, credited in the notice file, and is drawn in-house for the rest.

### Circuits that change over time

The solver gains capacitors and inductors, transistors, an op-amp and a 555 timer, so RC filters, debouncing, transistor switches and timers behave as they do on the bench. Only groups with a capacitor, inductor or transistor advance in time. Digital nets stay event-driven, the time step follows the chip's pin edges, and a group at rest stops stepping. A blinking LED therefore costs nothing between edges.

It is written in Dart so that it runs on all five platforms. A BSD-licensed Dart circuit solver is the starting point for its device equations, credited in the notice file. A fixed set of reference circuits and every lesson circuit run through an open circuit simulator in CI, and the waveforms must match within a stated tolerance.

### Instruments

All of the instruments probe the learner's own circuit and read the frames the simulator already produces:

- **Meter:** the tap-to-read probe, plus a two-lead mode for the voltage between any two points, and resistance on an unpowered circuit.
- **Oscilloscope:** two to four channels on any wire or part current, with time and volts per division, an edge trigger, single and run modes, cursors, and frequency, duty, peak-to-peak and RMS readouts.
- **Logic analyser:** the logic view gains decoders for serial, I2C, SPI, one-wire and IR remote codes, a trigger, and export to a standard waveform file.
- **Function generator and bench supply:** parts with front panels, which act as sources in the solver. The supply's current limit is modelled.
- **Serial monitor and plotter:** as today.
- **Network:** on a board with a radio, a Network tool beside the others shows where the board is on the simulated Wi-Fi, a browser that opens the board's own pages (the page's words and its links as buttons), the MQTT broker's messages with a line to publish to the board, and a phone that connects to the board over Bluetooth LE and writes to its characteristics. `omni sim run` does the same part way through a run with `--serial`, `--fetch`, `--publish` and `--ble`, and prints the network as the tool shows it.
- **Debugger:** breakpoints and stepping by source line on the chip model, with register, memory and EEPROM views. The source lines come from the line table the compiler already writes. On the interpreter, source stepping comes for free.

### From the bench to the real board

The workbench runs the wiring checks first. It then shows the wiring as a short list ("LED long leg -> resistor -> D9") for the real board to match, and flashes the same program through the existing paths. Once flashed, the real serial output and the simulated output sit side by side, and the check that passed in the simulator runs against the board.

### ESP32 on the bench

An MIT-licensed open ESP32 emulator now runs real ESP32-S3 firmware with Wi-Fi, and its classic ESP32 support is early. Before the planned simulator board for the ESP family is built, this emulator is tried behind a native bridge on the desktop and the hub, then measured on a phone. Whichever runs real firmware well enough becomes tier 1 for the ESP32. Until then, ESP code runs on the interpreter.

That interpreter path is built. The ESP32 DevKit, ESP32-S3, ESP32-C3, ESP8266 boards and the Pico W and Pico 2 W run the sketch's source with each board call answered by the simulator, behind the same runner controls and streams as the Uno: 3.3 V pins with their output resistance, each chip's ADC with its attenuation ranges and the ESP32's ADC2 lost to Wi-Fi, the DAC, touch, LEDC PWM, deep sleep that restarts the sketch with its RTC memory, Preferences kept across a reset, and FreeRTOS tasks taking turns on one interpreter. The circuit's `network` key gives the board Wi-Fi with DHCP and mDNS, an MQTT broker, web servers, a browser that fetches the board's own pages, and a phone over Bluetooth LE. Lessons check a fetched page, an MQTT message and an OLED's text with the `web`, `mqtt` and `display` checks. A sample runs on the ESP32, the ESP8266 and the Pico W too: its circuit, drawn for the Uno, moves onto that board's pins by the sample's own wiring table, and its source runs on the interpreter. The samples whose library the interpreter has no model of yet (the IR remotes, the 433 MHz radio, the RFID reader and the presence radar) say so plainly and the circuit still runs.

### Later

Several boards in one circuit, sharing a circuit as a file or link, and parts a learner defines without writing code are sized after the parts format lands. A 3D view of the bench is also a later item. It is a viewing mode on the same document, not a second editor.

## Platforms

| Feature | Android | iOS | macOS | Windows | Linux |
| --- | --- | --- | --- | --- | --- |
| Lessons, diagrams, quizzes | yes | yes | yes | yes | yes |
| Simulating shipped code | yes | yes | yes | yes | yes |
| Editing code and simulating it | yes, offline, or exact through the hub | yes, offline, or exact through the hub | yes, with arduino-cli or offline | yes, with arduino-cli or offline | yes, with arduino-cli or offline |
| Build step on real hardware | yes | no (no USB serial) | yes | after the Windows serial port work | yes |

App store rules allow running learner code in a teaching app inside an interpreter or simulator, which covers both mobile stores.

## Build plan

| Phase | Work | Size |
| --- | --- | --- |
| 1 | The shared layer: pins, buses, time, the first ten parts, the solver and the checks. The circuit format lessons declare. | 4 to 6 weeks |
| 2 | The Uno and Nano chip model, the simulator block and full-screen view, the serial monitor and plotter inside it | 6 to 8 weeks |
| 3 | Lesson engine and screens: the seven sections, the drawn diagrams, progress, quizzes, and the Foundations and Uno tracks. The offline interpreter for edited code, checked against the compiled program on every shipped lesson | 6 weeks for the lessons and 2 to 3 months for the interpreter, alongside phase 2 |
| 4 | The Pico W chip model, PIO and USB serial; the Pico track | 6 to 8 weeks |
| 5 | The simulator board for the ESP family, simulated Wi-Fi, and the ESP tracks | 8 to 10 weeks |
| 6 | Compiling edited code on the hub and desktop | 2 weeks |
| 7 | The remaining parts and the parts track; the Omni Den and capstone tracks | ongoing |
| 8 | The STM32 chip model and track, then the Pico 2 W | 3 to 5 months |
| W1 | The workbench editor: the document with derived nets, pan and zoom, the library, placing and moving with hole seating, wiring with bends and colours, selection, undo and redo, copy and paste, autosave, keyboard and screen-reader wiring, and `omni sim` verbs for every edit | 6 to 8 weeks |
| W2 | The code pane: line errors, an exact build where a compiler is reachable, the interpreter offline | 3 to 4 weeks, alongside W1 |
| W3 | Parts as data, moving the fourteen parts onto it, then twenty more | 3 weeks, then 1 to 3 days a part |
| W4 | The solver over time: capacitors, inductors, transistors, op-amp and 555, checked against a reference simulator in CI | 6 to 8 weeks |
| W5 | The instruments: oscilloscope, two-lead meter, decoders and export, function generator, bench supply | 4 to 6 weeks, after W4 |
| W6 | The debugger: line breakpoints, stepping, registers and memory | 4 to 5 weeks |
| W7 | Bench to board: the pre-flash check, the wiring list, serial side by side, the lesson check on the board | 2 to 3 weeks |
| W8 | The ESP32 emulator trial on the desktop and hub, then measured on a phone | 3 to 4 weeks |

The workbench phases run alongside the course phases. W1 to W3 give a usable workbench on the current solver in about three months, and W4 and W5 add the analog depth.

Each phase ships on its own, behind the Make tab, with every lesson checked on the simulator and on real hardware before it is published.

## Risks

- The ESP simulator board will not match real ESP behaviour in timing, Wi-Fi and register-level libraries. It is labelled, and lessons are checked on hardware.
- The Pico's chip model runs below real time on low-end phones when the code never waits. Most lesson code waits.
- The solver must report true currents. Its results are checked against hand calculations and multimeter readings in tests, because wrong numbers would teach wrong physics.
- The interpreter can drift from real compiled behaviour. Every shipped lesson runs both ways in tests and must give the same serial output and pin history.
- Two of the base libraries are young ports. They are taken in as our own code with their own test suites, and audited.
- Board package updates change compiled output, so the release pins every core version, as it already does.

## Decisions

1. **Editing code on a phone offline** [Approved]: the interpreter ships with the first courses, which moves it from the end of the plan into phase 3 and pushes the first release back by about 2 to 3 months. Editing through the hub only at launch [Rejected]: a learner without the hub could not change a lesson's code.
2. **STM32 boards** [Approved]: the Blue Pill and the Nucleo-F103RB, one F103 chip model. Other Nucleo boards [Rejected for now]: each is a new chip model.
3. **The Pico 2 W** [Approved]: Arm mode first, RISC-V mode later as a second core model.
4. **The speed benchmark** [Approved]: on an arm64 laptop the Dart Uno model ran a CPU-bound sketch (a CRC loop with serial, millis and PWM) at 9.2 times real time, 140 million instructions a second, and printed `-25536` for `30000 + 10000` as a real Uno does. It is repeated on a mid-range phone before any speed is promised. Measured again on 2026-12-15: 7.1 times real time and 109 million instructions a second for the same sketch under `dart test` on the laptop, and in a profile build on an arm64 phone emulator the blink and soil moisture samples ran at 9.0 to 9.1 times real time flat out and held 1.0 times at 1x.
5. **Track order after the Uno:** the ESP32 family, then the Pico, then STM32, because the kit and Omni Den lean on the ESP32.
