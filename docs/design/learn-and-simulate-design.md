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
  F["Foundations"] --> U["Arduino Uno and Nano"]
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

| Track | Lessons | What is new on this board |
| --- | --- | --- |
| Foundations | 8 | Electricity, the breadboard, Ohm's law, resistor codes, the multimeter, 3.3 V and 5 V, reading a datasheet, mains safety |
| Arduino Uno and Nano | 20 | Pins, PWM, analog input, serial, buttons and debouncing, timing with millis, arrays, functions, interrupts, EEPROM, I2C, SPI, libraries, low memory |
| ESP32 | 14 | Wi-Fi, a web page on the board, MQTT, Bluetooth LE, deep sleep, touch pins, the DAC, two cores and tasks, preferences in flash |
| ESP32-S3 and ESP32-C3 | 6 | Native USB, PSRAM, the RGB LED, the C3's RISC-V core and its pin limits |
| ESP8266 | 4 | Its single analog pin, boot pins, the ESP-01's two GPIOs, Wi-Fi on a tiny board |
| Pico W and Pico 2 W | 10 | 3.3 V logic, PIO state machines, two cores, the Wi-Fi chip, UF2 and BOOTSEL, the Pico 2's security and RISC-V mode |
| STM32 | 8 | Registers before libraries, clocks, timers and input capture, DMA, the debugger, the Blue Pill's USB |
| Every part, in depth | 24 | One lesson per part in the kit and the common sensors: motion, NFC, LCD, OLED, LED strips, relays, optocouplers, the buck converter, the GSM modem, Bluetooth serial, temperature and humidity, distance, IR, servo and stepper |
| Into Omni Den | 8 | The board firmware, adding a part, signed commands, automations from parts, wireless updates, battery boards |
| Capstone builds | 6 | The door hub, the away alarm, the desk panel, a smart switch, a weather station, a plant waterer |

That is 108 lessons. The 43 in `projects/hardware/learning-plan.md` map onto the Foundations, Uno, ESP32, parts and Omni Den tracks unchanged, and keep their numbers, so lessons already done stay done.

### The sections of a lesson

Every lesson has the same seven sections, in this order:

1. **Learn:** the idea in a few short paragraphs with diagrams. In front: the goal, the parts with have or missing, and a safety note where one applies. Collapsed: the deeper idea, the datasheet section to read, and the history of the idea when it helps.
2. **Wire:** the breadboard view and the schematic side by side, every wire lit in order, with plain lines such as "LED long leg -> resistor -> pin 9".
3. **Code:** the sketch with each block explained beside it, and the lines that matter highlighted.
4. **Simulate:** the simulator block with this lesson's circuit, running the code. The lesson's check runs here first.
5. **Build:** flash the real board and watch the same check pass on hardware. Skipped when the learner has no board yet, and offered again later.
6. **Try it:** two or three exercises, each with a hint, a check and an answer, run in the simulator or on the board.
7. **Done:** what was learned, a three-question quiz, and Next. When the part is an Omni Den device, "Add this to your home".

### Diagrams and illustrations

No lesson ships a bitmap of a circuit. Each lesson declares its circuit once: the board, the parts, and the nets. The app draws everything from that:

- the breadboard view, from the board maps and part footprints
- the schematic, with standard symbols laid out by a small automatic placer
- pin callouts on the board picture
- timing diagrams for PWM, serial frames, I2C and the ultrasonic echo, drawn live from the simulator's own pin history
- concept diagrams (current through a loop, a voltage divider, a pull-up) as small animated vector scenes with labelled values that follow the simulator

The simulator reads the same circuit, so the picture, the wiring and the running circuit are one model.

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
| 3 | ESP32, ESP32-S3, ESP32-C3, ESP8266, and Wi-Fi on every board | The sketch compiled for a simulator board, run on a small RISC-V core, with the Arduino calls answered by the simulator | Exact C behaviour, approximate timing, simulated Wi-Fi |

Tier 3 is labelled in the simulator: "Runs your code, not the real chip. Timing and Wi-Fi are simulated." Every lesson on those boards is also checked on the real board before it ships.

Code reaches the simulator three ways:

1. **Shipped code** (every lesson, exercise answer and sample) is compiled in the release workflow for every board it names and bundled, so it runs offline on every platform.
2. **Edited code** is compiled by arduino-cli on the computer, or on the hub when the phone is connected to it, through the hub's existing command channel. No new listener is added.
3. **Edited code offline on a phone** runs on an interpreter for the Arduino language that keeps each board's integer widths (a 16-bit `int` on the Uno), so a learner can edit and run any lesson with no hub and no network. It ships with the first courses.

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
4. **The speed benchmark** [Approved]: on an Apple M-series Mac the Dart Uno model ran a CPU-bound sketch (a CRC loop with serial, millis and PWM) at 9.2 times real time, 140 million instructions a second, and printed `-25536` for `30000 + 10000` as a real Uno does. It is repeated on a mid-range phone before any speed is promised.
5. **Track order after the Uno:** the ESP32 family, then the Pico, then STM32, because the kit and Omni Den lean on the ESP32.
