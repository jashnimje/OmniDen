# One Maker Engine for Every Board and Tool

> Status: approved, 2026-12-22. Proposes one engine behind the workbench, the lessons, the samples and the maker tools, so every board and every tool goes through one core API. Builds on [learn-and-simulate-design.md](learn-and-simulate-design.md) (approved) and plugs into [projects-and-pcb-design.md](projects-and-pcb-design.md). The owner approved the design on 2026-12-22 with every board in scope, and it is being built.

## Problem

Omni Den simulates nine boards, flashes four chip families, runs a serial terminal, checks lessons and builds circuits on a workbench. Each of these grew as its own feature, so each carries its own idea of what a board is, what a part is and how a program runs. The repo holds nine hand-written board tables, three part vocabularies, eight lists of build targets and six code paths that flash a board.

The copies already disagree. The simulated ESP32-S3 reads analog values on GPIO 11 to 20 while Wi-Fi is on, and the real board's firmware treats those pins as unreadable for exactly that reason. The simulator lets a learner wire a button to the S3's GPIO 45, which the firmware refuses because it picks the flash voltage at boot.

The live simulator (run, pause, step, press a button, turn a knob) runs inside the app. The `omni` CLI and agents can only do a batch run, which breaks the repo's rule that every app action has a CLI equivalent through one core API. A lesson for an ESP32 cannot be put on a real ESP32 from the lesson, though the app flashes an ESP32 from the samples page. Adding a board means editing at least nine files in four packages and the firmware, and nothing checks that they agree.

## Requirements

1. Every board is described once, and the simulator, the interpreter, the app's drawings, the flasher, the build tools, the firmware and the agent tools all read that one description.
2. A maker sees the same steps on every board and every target: pick a board, wire parts, write code, build, simulate, flash, watch serial, debug and check. A step that a board, a target or the device in hand cannot do is shown greyed, with the reason in one line.
3. A program runs on a chip model, on the interpreter or on a real board behind the same controls and the same event stream, and the maker always sees which of them runs it and how exact it is.
4. Everything the workbench, a lesson or a maker tool does can be done from the `omni` CLI and, at the access the user allows, by an agent over MCP, through the same core command.
5. Adding a board or a part is one data file plus its tests, and a board that fails the conformance suite cannot join the catalogue.
6. Flashing a real board, writing to its serial port and pulling its reset lines stay the user's own actions, at every agent access level.
7. Each migration step leaves the app, the CLI and every lesson working, with its automated tests passing.

## At a glance

| Concern | Today | Proposed |
| --- | --- | --- |
| What a board is | Nine tables in the sim, the interpreter, the app, the engine, the firmware and the MCP tools | One data file per board, read by every package and generated into the firmware's pin table |
| What a part is | 24 simulator kinds, 13 firmware peripheral types, 9 add-pin kinds, with different ids for the same part | One part file per kind, carrying its simulator model, its firmware peripheral type and its add-pin kind |
| Running a program live | `SimCore` in the app, in an app isolate | Engine sessions with `session.*` commands and one event stream, used by the app, the CLI and MCP |
| Running a program in a batch | `sim.run`, `learn.verify` and the CI lesson check, each building its own simulation | `session.runFor` on the same session code |
| Building a sketch | arduino-cli called from the app, plus five build scripts with their own target lists | `build.run` in the engine, with toolchains (prebuilt, interpreter, arduino-cli, the hub) chosen per board from the catalogue |
| Flashing | Six paths, with chip ids worked out inside widgets | `board.flash` of an artifact, with the flasher named by the board file |
| Serial | The terminal, the board channel and the simulator's monitor are separate commands with separate event shapes | One port list where a simulated board's serial port is a port like a USB one |
| What a board supports | Scattered checks, many in the UI | `catalog.support`: board, target and device capabilities intersected in the engine, each refusal with a reason |
| Lesson Build step | Uno and Nano only | Every board with a flasher, once its program is built |
| Samples | App assets with their own index | Content embedded in the engine beside the lessons |
| Tests | Strong per package, no test that the tables agree | A conformance suite every board and target runs, and a parity test that every maker command has its CLI verb, policy entry and app call |

## What exists today

### Board descriptions

Each of these lists boards with their pins, and each was written by hand:

1. `packages/omniden_sim/lib/src/boards/boards.dart`, `BoardSpec`: nine boards with their header pins, what each GPIO is for (`PinUse`: analog, input only, strapping, flash, USB, serial, LED, PWM), ADC ranges, DAC and touch pins, ADC2 pins, default I2C, SPI and serial pins, and the chip model id.
2. `packages/omniden_interp/lib/src/board.dart`, `Board`: the same nine ids with integer widths, predefined macros and pin names, and again the DAC pins, touch channels, UART pins and clock speed per board, in `switch` expressions on the id.
3. `packages/omniden_app/lib/ui/boards/board_maps.dart`, `BoardMap`: the nine header drawings again, as left and right rows with logic volts and preferred GPIOs per kind of part. `boardMapFor` resolves only five of them, by ids and aliases of its own (`picow`, `rp2040`, `esp32-s3`).
4. `packages/omniden_engine/lib/src/devices/board.dart`: `boardGpios` (the S3's GPIO ranges and the pins its flash, PSRAM and USB hold) and `strappingPins` (ESP8266, ESP32, S3), keyed by the type the firmware reports.
5. `firmware/omniden_node/omni_core.cpp`: `BoardProfile` and per-pin capability bits (`esp32Caps`, `esp32s3Caps`, `esp8266Caps`, `esp01Caps`, `picoWCaps`, `unoCaps`) for six profiles, `esp01` among them, which no other table has.
6. `packages/omniden_engine/lib/src/api/flash_commands.dart`, `FlashCommands.chips`: eight chip ids, with `esp32s2` and `esp32c6`, which no other table has, and `uno` standing for the Nano.
7. `packages/omniden_app/lib/ui/boards/firmware_sheet.dart`, `firmwareChips`: four boards and their firmware assets.
8. `packages/omniden_app/lib/tools/samples/sample_index.dart`, `sampleBoards`: four boards with their build target and image extension.
9. `packages/omniden_engine/lib/src/mcp/omni_mcp.dart`, `_boards`: four boards with their build target, Wi-Fi, and the usable pins written out as text for the `generate_mcu_firmware` tool.

Where the copies disagree:

- **ESP32-S3 ADC2:** the sim's `_esp32s3` marks GPIO 1 to 20 analog and sets no `adc2Pins`, so `SimBoardHal._adc2Blocked` never blocks a read. The firmware's `esp32s3Caps` gives `CAP_ADC` only to GPIO 1 to 10, because ADC2 (11 to 20) does not read while Wi-Fi is on. A sketch that works in the simulator reads nothing on the real board. Fixed: the simulator's S3 now lists GPIO 11 to 20 as ADC2.
- **ESP32-S3 GPIO 45:** the firmware gives it no capabilities, as a high level at boot picks 1.8 V flash. The sim marks it strapping only, so a part can be wired to it with no warning beyond the strapping note. Settled from Espressif's S3 hardware guide: GPIO 45 is a strapping GPIO with a weak pull-down, usable once the chip has started, the same hazard as the classic ESP32's GPIO 12, which every table offers with its strapping warning. The catalogue marks it strapping, the simulator and the engine already agree, and the firmware's refusal is the one listed difference until it reads the generated table.
- **ESP32-C3:** the simulator, the lessons (`lessons/esp32_s3_c3`) and the flasher accept it, and the firmware stops its compile with `#error`. Nothing tells the maker that a C3 runs their sketch but cannot become an Omni Den board, because no table carries that fact. Recorded: the catalogue's C3 answers `omni_firmware` with ok false and that reason, and the firmware is unchanged.

### Part vocabularies

- The simulator's `partKinds` in `packages/omniden_sim/lib/src/parts/catalog.dart` and `catalog_modules.dart`: 24 kinds such as `led_strip`, `pir` and `button`.
- The firmware's peripheral types, `boardPeriphTypes` in `packages/omniden_engine/lib/src/devices/board.dart`: 13 types such as `ws2812`, `ir_rx` and `nfc_rc522`.
- The add-pin flow's `PinPart` in `packages/omniden_app/lib/ui/boards/pin_parts.dart`: 9 kinds such as `motion`, `contact` and `light`, each with its own wiring text.

The same WS2812 strip is `led_strip` in a circuit and `ws2812` on a real board, and a PIR sensor is `pir` in a circuit and `motion` in the add-pin flow. How a part looks is app code in five files that switch on the kind id (`ui/simulator/part_art.dart`, `schematic.dart`, `breadboard_layout.dart`, `circuit_view.dart` and `ui/workbench/part_library.dart`), so a new part needs app code before it can be drawn. Resistor colour bands are worked out twice in the app (`ui/simulator/part_art.dart` `resistorBands` and `tools/calc/resistor.dart`), and SI values are formatted twice (`omniden_sim/lib/src/bench/si.dart` and `omniden_app/lib/tools/calc/units.dart`, both with a `formatSi`).

### Running a program

`Simulation` already runs both kinds of program behind the one `Chip` interface: `Atmega328p` runs compiled HEX and `InterpretedChip` runs sketch source on the interpreter. What is fragmented is everything around it. A `Simulation` is built in seven places:

1. `packages/omniden_app/lib/ui/simulator/sim_core.dart`, `SimCore`, hosted by `IsolateSimHost` in `sim_host.dart`. It is the only live runner: run, pause, step, reset, speed, controls, serial, watch, measure and live property changes (`SimOp`). The lesson simulator block, the samples and the workbench all use it.
2. `packages/omniden_engine/lib/src/api/sim_commands.dart`, `sim.run`: a batch run of up to 60 s of simulated time on `runIsolated`, with no pause or step.
3. The same file's `sim.check`, which builds a `Simulation` only to read its wiring problems.
4. `packages/omniden_engine/lib/src/api/learn_commands.dart`, which builds one for the problems `learn.wiring` reports.
5. `packages/omniden_engine/lib/src/learn/lesson_check.dart`, which runs a lesson check for `learn.verify` on an `Isolate.run` started in `learn_commands.dart`.
6. `packages/omniden_engine/lib/src/learn/sim_hal.dart`, `SimHal`, which drives a sketch beside a circuit for tests.
7. `packages/omniden_engine/tool/lesson_check.dart` in CI.

Three isolate wrappers do the same job: `api/isolated.dart` `runIsolated`, the `Isolate.run` calls in `learn_commands.dart`, and the app's `IsolateSimHost`. Inside `Simulation` one board id is looked up twice, with `boardById` for the sim's `BoardSpec` and with `Board.byId` for the interpreter's `Board`.

### Building

Build targets (FQBNs) are listed in eight places: `omniden_app/lib/tools/samples/sample_index.dart`, `omniden_app/tool/samples.dart`, `omniden_app/tool/sample_sims.dart`, `omniden_app/tool/firmware_assets.dart`, `omniden_engine/tool/lesson_hex.dart`, `omniden_engine/lib/src/mcp/omni_mcp.dart`, `firmware/omniden_node/check.sh` and the table in `firmware/omniden_node/README.md`. Board core versions are pinned in two of them, `lesson_hex.dart` (`arduino:avr` 1.8.8) and the firmware README (four cores).

The compiler is started from the app: `omniden_app/lib/service/arduino_cli.dart` builds and uploads a sample for `ui/tools/sample_flash.dart`. No core command builds a sketch, so the CLI and agents cannot build, and a phone cannot ask the hub to build, though the learn design approved that path.

### Flashing

1. `board.flash` and `board.write` (`api/flash_commands.dart`): the ESP ROM loader and STK500, chosen by chip id.
2. `learn.flash` (`api/learn_commands.dart`): refuses every board but the Uno and the Nano with "has no flasher yet", though the ESP flasher exists. The lesson Build sheet (`ui/learn/lesson_build.dart`) names only "Uno" or "Nano".
3. `ui/tools/sample_flash.dart`: an arduino-cli upload on a computer, or `board.flash` with the chip id worked out in the widget (`widget.board == 'uno' ? 'uno' : widget.board`).
4. `ui/boards/firmware_sheet.dart`: Omni Den's firmware images, with `esp32` mapped to `esp` in the widget, and the Pico W written to its BOOTSEL drive by `service/pico_drive.dart`.
5. `service/hub_flash.dart`: turns a `board.flash` into a `board.write` with the image bytes when the app talks to a hub.
6. `board.update`: the signed over-the-air update to a board already running Omni Den.

### Serial

The terminal (`api/serial_commands.dart`, `serial.data` events), the board protocol channel (`devices/serial_channel.dart`) and the real-board lesson check (through `serial.send`) share the engine's port links: `transports/native_serial.dart` on a computer, and the app's `service/usb_links.dart` and `service/bluetooth_links.dart` on a phone. The simulator's serial monitor is a `SimOp.serial` inside the app's `SimCore`, with its own command and its own frame shape. The terminal's text handling (line endings, hex view) is app code in `tools/terminal/terminal_text.dart`.

### Where the app reaches past the core API

The repo's own rule (`AGENTS.md`) is that the app holds no logic. Edits on the workbench do go through `sim.*` (`ui/workbench/workbench_controller.dart`). Running the simulator does not: 18 files under `ui/simulator` and `ui/workbench` import `package:omniden_sim` directly, and `SimCore` runs the simulation in the app. The compiler, the sample index, the calculators, the terminal's text handling, the Pico drive writer and the chip id mapping for flashing are app code too.

```mermaid
flowchart LR
  subgraph app["omniden_app"]
    simcore["SimCore, the only live runner"]
    acli["arduino_cli.dart, the only compiler call"]
    maps["BoardMap, PinPart, sample boards, firmware chips"]
    flashui["Three flash screens, chip ids mapped in widgets"]
  end
  subgraph engine["omniden_engine"]
    simrun["sim.run, batch only"]
    learnv["learn.verify and learn.flash, Uno and Nano"]
    flash["board.flash and board.write"]
    tables["boardGpios, strappingPins, flash chips, MCP boards"]
  end
  subgraph simp["omniden_sim and omniden_interp"]
    spec["BoardSpec and Board, two tables of nine boards"]
    simulation["Simulation"]
  end
  cli["omni CLI and MCP"]
  fw["firmware BoardProfile pin bits"]
  simcore --> simulation
  simrun --> simulation
  learnv --> simulation
  flashui --> flash
  flashui --> acli
  learnv --> flash
  cli --> simrun
  cli --> learnv
  cli --> flash
```

## Design

### Layers

```mermaid
flowchart TB
  subgraph clients["Clients"]
    app["App: workbench, lessons, samples, tools. Draws and sends commands"]
    cli["omni CLI"]
    mcp["MCP tools"]
  end
  subgraph api["Core API in omniden_engine"]
    table["OmniEngine.handle, the command table"]
    policy["Agent policy, by command and target"]
  end
  subgraph maker["maker/ in omniden_engine"]
    catalogCmds["catalog commands"]
    build["Toolchains and artifacts"]
    sessions["Sessions and the event stream"]
    targets["Targets: chip model, interpreter, real board"]
    content["Lessons, samples, checks, exporters"]
  end
  subgraph simpkg["omniden_sim"]
    doc["Circuit document and its nets"]
    runner["Simulation: parts, solver, network world"]
    chips["Chip models: ATmega328P now, more later"]
  end
  interp["omniden_interp: sketch interpreter and board libraries"]
  subgraph dev["devices and transports in omniden_engine"]
    flashers["Flashers: ESP ROM, STK500, UF2 drive, signed OTA"]
    links["Port links: tty, phone USB, Bluetooth, sim ports"]
  end
  catalog["omniden_catalog: boards and parts as data"]
  firmware["firmware/omniden_node, pin table generated"]
  clients --> table
  table --> policy
  table --> maker
  content --> sessions
  build --> targets
  sessions --> targets
  targets --> runner
  targets --> flashers
  targets --> links
  runner --> doc
  runner --> chips
  runner --> interp
  catalogCmds --> catalog
  runner --> catalog
  interp --> catalog
  catalog --> firmware
  classDef accent fill:#bbdefb,stroke:#1565c0,color:#0d47a1,stroke-width:2px
  class catalogCmds,build,sessions,targets,content,catalog accent
```

The app, the CLI and MCP call the command table and nothing below it. The maker module owns sessions, targets, toolchains, content and the catalogue commands. The simulator and the interpreter keep their jobs and lose their board tables. Port links and flashers stay in `devices/` and `transports/`, where the home's board channel uses them too.

```mermaid
flowchart LR
  data["boards/ and parts/ data files"] --> catalog["omniden_catalog"]
  catalog --> interp["omniden_interp"]
  catalog --> sim["omniden_sim"]
  interp --> sim
  sim --> engine["omniden_engine with maker/"]
  catalog --> engine
  engine --> app["omniden_app"]
  catalog --> header["firmware pin table, a generated C header"]
  classDef accent fill:#bbdefb,stroke:#1565c0,color:#0d47a1,stroke-width:2px
  class data,catalog,header accent
```

**Where the catalogue lives.** [Approved] Boards and parts as data files in `boards/` and `parts/` at the repo root, read by a new pure Dart package `omniden_catalog` and embedded as generated Dart, the way `drivers/` and `lessons/` already are, with a generated C header for the firmware. Every package reads one model, and a board is added by adding a file. [Rejected] One Dart table in `omniden_sim` that the others import: `omniden_sim` depends on `omniden_interp`, so the interpreter could not import it without a cycle, and the firmware could not read it at all. [Rejected] Keep the tables and add a test that they agree: it catches drift after the fact and still needs nine edits for every board.

**Where the runtime lives.** [Approved] A `maker/` module inside `omniden_engine`, which already has the command table, the agent policy, the port links, the flashers, the database and the isolate runner. [Rejected] A separate `omniden_maker` package: it needs the engine's port links and flashers, and the engine's board channel needs the same links, so the package would either depend back on the engine or split one set of links in two.

### Core abstractions

| Abstraction | What it holds | Today | Home |
| --- | --- | --- | --- |
| Board profile | id, name, chip, module variant, header rows and labels, per-pin uses, buses and their default pins, ADC, DAC and touch, supplies, interpreter facts (integer widths, macros), build entries, flasher, firmware profile, board-level capabilities | nine tables | `boards/<id>.board.yaml` |
| Part kind | pins, properties, controls, artwork and symbol, electrical stamp, checks, behaviour model id, firmware peripheral type, add-pin kind, footprints (for the projects doc) | three vocabularies | `parts/<kind>.part.yaml`, model in `omniden_sim` |
| Circuit document | parts, wires, holes, layers, with the nets worked out from the drawing | `bench/document.dart` | `omniden_sim`, unchanged |
| Program | sketch files and build options | the circuit row's `programJson`, lesson and sample folders | engine database and content |
| Toolchain | turns a program into an artifact for a board | `arduino_cli.dart` and the build scripts | `maker/toolchain/` |
| Artifact | HEX, BIN images with their offsets, UF2, or an interpreter unit, with its line table and the toolchain, core and library versions that made it | files and app assets | `maker/` artifact store |
| Target | where an artifact runs: the chip model, the interpreter or a real board on a port, each with its capabilities and fidelity | implicit in `Simulation` and the flash paths | `maker/target/` |
| Session | one program on one target with one circuit, its lifecycle and its event stream | the app's `SimCore` | `maker/session/` |
| Check | an expectation run against a session | `learn/lesson_check.dart` | `maker/` |
| Project | the maker's unit of work: circuits, programs, boards and targets, layout stages | not built | [projects-and-pcb-design.md](projects-and-pcb-design.md) |

### The board file

A board file carries every fact the nine tables carry today, once. The shape, with the values shortened:

```yaml
id: esp32s3
name: ESP32-S3 DevKitC-1
chip: esp32s3
module: n16r8
logic: 3.3
capabilities: [gpio, adc, pwm, touch, i2c, spi, uart, timers, interrupts, wifi, ble, deep_sleep, nvs, usb_native, psram]
header:
  left: [3V3, RST, 4, 5, 6, 7, 15, 16, 17, 18, 8, 3, 46, 9, 10, 11, 12, 13, 14, 5V, G]
  right: [TX=43, RX=44, 1, 2, 42, 41, 40, 39, 38, 37, 36, 35, 0, 45, 48, 47, 21, 20, 19]
pins:
  1-10: [digital, analog, touch, pwm]
  11-14: [digital, analog_no_wifi, touch, pwm]
  0, 3, 46: [digital, strapping]
  45: [digital, strapping: high at boot picks 1.8 V flash]
  19-20: [usb]
  26-37: [reserved: flash and PSRAM on the N16R8 module]
  43-44: [serial]
buses:
  i2c: [{sda: 8, scl: 9}]
  spi: [{mosi: 11, miso: 13, sck: 12, ss: 10}]
adc: {bits: 12, full_scale: {0: 0.95, 2.5: 1.25, 6: 1.75, 11: 3.1}}
interp: {int_bits: 32, char_signed: false, clock_mhz: 240}
build:
  - toolchain: arduino-cli
    fqbn: esp32:esp32:esp32s3:CDCOnBoot=cdc,PSRAM=opi,FlashSize=16M,FlashMode=qio,PartitionScheme=app3M_fat9M_16MB
    core: esp32:esp32@3.3.12
    artifact: bin
flash: [{method: esp_rom, chip: esp32s3}]
firmware: {profile: esp32s3}
simulate: [interp]
```

`omniden_catalog` validates every file when it is embedded: ids unique, every pin on the header known, every bus pin a real GPIO, every capability backed by the facts it needs (an `adc` capability needs an `adc` block), every build entry naming a toolchain that exists. The generator writes `built_in_catalog.g.dart` for the Dart packages and `omni_boards.g.h` for the firmware, and CI fails when either is stale, as it does for a stale lesson `.hex`.

**Module variants.** [Approved] A board file names its module (`n16r8`), and a second module is a second file that inherits from the first and overrides its pins. Today the sim's S3 marks GPIO 35 to 37 as the flash, and the firmware marks 26 to 32 as the flash and 33 to 37 as the PSRAM, because the firmware is written for the N16R8 module and says so only in a comment. [Rejected] One file per chip with every module's pins merged: a pin free on one module and taken on another would be ambiguous.

**The firmware pin table.** [Approved] `omni_core.cpp` reads its per-pin capability bits from the generated header, so the firmware and the simulator cannot disagree about a pin. The header is checked in, so the firmware still builds with plain arduino-cli. [Rejected] Keep the hand-written C tables beside the catalogue: a third copy of the same facts, with a test that can only compare after the fact.

### Capabilities

One model answers "can I do this here", at three layers:

1. **The board:** what the hardware has. Board level: `gpio`, `adc`, `dac`, `pwm`, `touch`, `i2c`, `spi`, `uart`, `timers`, `interrupts`, `wifi`, `ble`, `bt_classic`, `deep_sleep`, `nvs`, `eeprom`, `usb_native`, `psram`, `pio`, `omni_firmware`. Pin level: `digital`, `input_only`, `pullup`, `pulldown`, `analog`, `analog_no_wifi`, `dac`, `touch`, `pwm`, `servo`, `strapping`, `reserved`, `serial`, `usb`, `led`.
2. **The target:** what the place the program runs can do with each maker capability below. The chip model steps by instruction and the interpreter does not, the simulators have no I2S or CAN model and flash no board, a real board has no pause, stepping or speed and nothing the app presses for you, and a probe pauses, steps and debugs. Each target also states its fidelity: `cycle` (the Uno's chip model), `instruction`, `source` (the interpreter) or `hardware`.
3. **The device in hand:** what the computer or phone running the engine can reach, from the existing table in `platform/platform_parity.dart`: USB serial (none on iOS), a local compiler (computers and the hub), a BOOTSEL drive (Android), and a debug probe, which no device drives yet.

`catalog.support {board, target?, capability}` intersects the three and returns `{ok, why, layer}`, with the one-line reason taken from the first layer that refused, board, then target, then device: "Pause needs the simulator. On the real board the program runs at full speed." or "This iPhone has no USB serial of its own. Plug the board into a hub computer, and use this app as its screen." `catalog.support {board, target?, capabilities: [...]}` answers a screen's whole set in one call, and `pins: all` with pin capabilities answers every GPIO for a pin picker. With no target the target layer is not asked, so a flash button asks the board and the device before a port is picked. The app renders `ok`, shows `why` as the greyed control's tooltip and spoken hint and on a tap, and the CLI prints the same words. The same answer drives the workbench's pin picker, the session bar, the Network tool, the lesson Build button, the sample and firmware flash buttons and the project Tests real-board option, so a control is greyed for the same reason everywhere.

The capability list is the maker steps' controls, one name per control, in the catalogue's `MakerCap`: `run`, `pause`, `step_instruction`, `step_ms`, `reset`, `speed`; one input per part control kind (`input_press`, `input_toggle`, `input_range`, `input_text`); `serial` and `serial_monitor`; `wifi`, `mqtt`, `http` and `ble`; the peripheral classes `gpio`, `adc`, `dac`, `pwm`, `touch`, `i2c`, `spi`, `uart`, `i2s`, `can`; and `build`, `flash` and `debug`. `boards/FORMAT.md` documents what each reads. Stepping by line, breakpoints, inspecting and measuring join the list with the debugger and instruments that use them, as no control touches them yet.

The device in hand is the device the engine runs on. On Android that is the phone, with the engine in its service. On iOS and the desktop it is the device the app runs on, or the hub computer when the app is a hub's screen, which is where the boards are plugged in then. A lesson's Build step adds one fact of its own to the answer, `layer: lesson`: the lesson must carry a program built for the board's flasher, as the engine builds no sketch until the toolchains phase.

[Approved] Three layers intersected in the engine, with a reason per refusal. [Rejected] One flat capability list per board: "pause" on an Uno is true in the simulator and false on the real board, so a flat list either lies or needs a second table. [Rejected] Checks in the UI: they drift, the CLI cannot see them, and they break the no-logic-in-the-app rule.

### Toolchains and artifacts

| Toolchain | Where it runs | Makes | Used for |
| --- | --- | --- | --- |
| `prebuilt` | everywhere, offline | the artifacts shipped with lessons, samples and Omni Den's firmware | the Uno lessons, the samples, the firmware sheet |
| `interp` | everywhere, offline | an interpreter unit, with line and column errors | every board on the interpreter target, edited code on a phone |
| `arduino-cli` | a computer or the hub | HEX, BIN images or UF2, and the line table from the ELF | edited code for the chip model and for real boards |
| `hub` | a phone connected to its hub | what the hub's `arduino-cli` makes | edited code on a phone, through the existing command channel with no new listener |

`build.run {board, program | circuit | lesson | sample, target?}` picks the first toolchain the device can reach that makes an artifact the target can run, and says which it used. An artifact is cached by a hash of its source files, board, build entry, core version and library versions, so a lesson built once is not built again. The board file pins the core version, and a `libraries` list pins the library versions the catalogue allows. [Approved] The compiler runs in the engine as a toolchain, so the app, the CLI and the hub share one build path. [Rejected] Keep `arduino_cli.dart` in the app: the CLI and agents cannot build, and a phone cannot use the hub's compiler.

### Targets

| Target id | Runs | Needs | Fidelity |
| --- | --- | --- | --- |
| `sim.chip` | the compiled program on the board's chip model | a board with a chip model (the Uno and the Nano today, the Pico and STM32 boards later), and a HEX or BIN artifact | `cycle` on the Uno, `instruction` on later chips |
| `sim.interp` | the sketch source on the interpreter, with board calls answered by the simulator | interpreter facts in the board file | `source`, labelled "Runs your code, not the real chip" |
| `board:<port>` | the artifact on a real board | a port (`usb:1a86:7523`, a tty path, `bt:` for classic Bluetooth, `uf2:` for a BOOTSEL drive) and a flasher in the board file | `hardware` |
| `probe:<id>` | the artifact on a real board under a debug probe, with breakpoints and registers | SWD or JTAG pins in the board file and a probe on a desktop or the hub | `hardware` |

`target.list {board?}` lists the simulator targets a board offers and every real port the device sees, so the target picker is one list. A board's default target is its most exact simulator target. Choosing a port picks the real board.

### Sessions

A session is one program on one target with one circuit. It is the only way anything runs, for the workbench, a lesson's simulator block, a sample, a check in CI, an agent's run and a real board.

```mermaid
stateDiagram-v2
  [*] --> Opened: session.open
  Opened --> Built: build, or a prebuilt artifact
  Opened --> Failed: build error with its line
  Failed --> Opened: program edited
  Built --> Paused: simulator targets load paused
  Built --> Flashing: real board
  Flashing --> Running: flashed, monitor open
  Paused --> Running: run
  Running --> Paused: pause
  Paused --> Paused: step
  Running --> Halted: the program stopped
  Halted --> Paused: reset
  Running --> Stopped: stop, or the wiring changed
  Paused --> Stopped: stop
  Stopped --> Built: restart with changes
  Stopped --> [*]: close
```

The commands, each taking `session` after `session.open`:

- `session.open {circuit | lesson | sample | project, program?, target?}` returns the session id, the target, its fidelity and its `catalog.support` answer.
- `session.run {speed?}`, `session.pause`, `session.step {by: instruction | line | ms, count?}`, `session.reset`, `session.stop`, `session.close`.
- `session.control {part, name, value}` presses a button, turns a knob or sets a temperature. `session.prop {part, name, value}` changes a part's value while it runs, as the workbench does now.
- `session.serial {port?, text | data}` types on the serial monitor. `session.watch {pins?, frames?}` subscribes to events, and `session.measure {at | between}` probes a voltage or current.
- `session.runFor {ms}` runs headless for a stretch of simulated time and returns what it printed, its problems and each wired pin's history. It replaces `sim.run` and the batch runs in `learn.verify` and the CI lesson check.
- `session.check {check | lesson | exercise}` runs a check against the session, on any target.
- `session.list` and `session.show`.

Every session event is one envelope on `OmniEngine.events`:

```json
{"event": "session.event", "session": "s3", "seq": 412, "t": 1250000000, "kind": "serial", "data": {"port": "uart0", "text": "ready\n"}}
```

`t` is simulated nanoseconds on a simulator target and wall time on a real board. `seq` lets a client see a gap.

| `kind` | Carries |
| --- | --- |
| `state` | the new lifecycle state, and why it changed (a halt, a wiring change) |
| `build` | toolchain progress and diagnostics with file, line and column |
| `flash` | flasher progress, as `board.flashProgress` today |
| `pin` | a watched pin's level or voltage |
| `part` | a part's drawable state (an LED's current, the LCD's characters) |
| `serial` | bytes or text on a port |
| `net` | a simulated Wi-Fi join, MQTT message, page fetch or BLE write |
| `problem` | a wiring or run problem, with its parts, its one-line physics and its lesson |
| `check` | a check line passing or failing |
| `frame` | a coalesced snapshot for a screen: time, speed achieved, parts, net voltages and pins, what `SimCore.frame` builds today |
| `error` | anything that ended a command, in the engine's error shape |

A screen asks for `frame` events at its refresh rate (`session.watch {frames: 30}`) and gets at most that many. The CLI's `omni session watch` prints the other kinds as newline-delimited JSON. [Approved] One envelope with typed kinds, and frames as an opt-in summary. [Rejected] Frames only, as `SimCore` sends now: the CLI and agents would have to diff snapshots to find a serial line. [Rejected] A separate event name per kind: every client subscribes to a dozen names, and each new kind means changing every client before it can see it.

**Chip model and interpreter behind one session.** Both already sit behind the `Chip` interface inside `Simulation`, so the session wraps `Simulation` once and the two differ only in their capabilities and fidelity. The commands are the same. `step` by `instruction` works on the chip model, by `line` on the interpreter (and on the chip model once the debugger reads the artifact's line table), and by `ms` on both. EEPROM and Preferences kept across a reset belong to the session. [Approved] The target is fixed when the session opens, and the session says which runs. [Rejected] Switching between the chip model and the interpreter inside one session when a compiler appears or goes: the pin history and the timing would change under the learner with no edit of theirs.

### Real hardware as a target

A session on `board:<port>` builds or takes the artifact, flashes it with the board file's flasher (`flash` events), then opens the serial monitor on the same port (`serial` events). `reset` pulses DTR and RTS where the board and the port allow it. `pause`, `step`, `controls` and `measure` answer `unsupported` with their reason, and the learner presses the real button. `session.check` on a board session runs the lesson's check against the port, as `learn.verify` does on a real Uno today, so one check runs on every target. `learn.flash` becomes `board.flash` of the lesson's artifact, so every board with a flasher can be flashed from its lesson once its program is built. A simulator session and a board session on the same lesson can be watched side by side, which is the "serial side by side" step in the learn design.

`board.flash {port, artifact | file | images}` stays the one flasher command and takes an artifact id. The chip id comes from the board file, so no widget works it out. The Pico W's UF2 is written to its BOOTSEL drive through a drive-writer link the app provides, the way `SerialLinks` brings the phone's USB ports to the engine: the app only opens the drive, and the engine decides what to write.

**Simulated boards on the port list.** [Approved] A simulator session's first UART appears in `serial.ports` as `sim:<session>`, and the terminal, the board protocol channel and a lesson check open it like a USB port. The Omni Den firmware's Uno HEX running on the chip model is then a simulated Omni Den board that the home finds through its normal serial discovery. That is the "simulated boards in the home" item of the learn design, with no channel of its own. [Rejected] A separate serial monitor for the simulator, as today: two monitors with two event shapes, and the home's board channel cannot reach a simulated board.

### The network world

A circuit's `network` key builds a `NetworkWorld` (Wi-Fi with DHCP and mDNS, an MQTT broker, web servers, a browser and a BLE phone) inside each `Simulation` today. It moves to the session, so the later several-board circuits share one world, and its traffic comes out as `net` events. A real board's network traffic is not observable this way, and its `network_world` capability says so.

### Debugging

The debugger commands are `session.break {file, line}`, `session.unbreak`, and `session.inspect {what: registers | memory | eeprom | variables}`. The interpreter supports source stepping and variables from its own tree. The chip model supports instruction stepping and registers now, and source lines once the artifact carries the line table, which is phase W6 of the learn design. A real board supports none of them until a debug probe target exists.

### Lessons, samples and checks

Lessons keep their folders and their format ([lessons/FORMAT.md](../../lessons/FORMAT.md)). Samples move from `omniden_app/assets/samples/` to a top-level `samples/` folder, embedded by the engine as the lessons are, and get `sample.list`, `sample.show` and `sample.open`. A lesson, an exercise and a sample are then the same kind of content to a session: a circuit, a program, its artifacts and its checks. `learn.verify` becomes a thin command that opens a session, runs `session.check` and records progress. [Approved] One content pipeline in the engine. [Rejected] Keep the samples as app assets: the CLI and agents cannot list or run them, and their build target list is a ninth copy.

### Projects and export

[projects-and-pcb-design.md](projects-and-pcb-design.md) owns projects, the breadboard, perfboard and PCB stages and the editing tools. This engine's contract with it:

1. A project names its one circuit document, its programs, and its chosen boards and targets. Several boards in a project live as several boards inside that one circuit. The engine keeps no project state beyond what that doc defines.
2. Every editing tool is an edit command on the circuit document with an exact undo, as today's `sim.*` verbs are, so each tool gets a CLI verb and an agent policy entry the same way.
3. The perfboard and PCB stages read the nets and part pins from the same document, and each part's footprint from its part file's `footprints` key, which that doc defines.
4. Exporters register with the engine: diagram.json (built), a numbered sketch folder (built, as `learn.export`), a firmware artifact, the wiring list, and the fabrication outputs that doc defines. `export.formats` lists them and `export.run {source, format}` runs one.
5. `session.open {project}` runs a project's circuit and program like a lesson's.

### Adding a board or a part

A board:

1. Add `boards/<id>.board.yaml`.
2. Run `dart run tool/embed_catalog.dart`, which writes the Dart catalogue and the firmware header.
3. Run `dart test`. The conformance suite runs the new board on every target its file names. A capability with no probe fails the suite.
4. The board then appears in the workbench's board picker, `omni catalog list`, the MCP board list, the flash chip list and the build tools, with nothing else edited.

A new chip model, a new flasher or a new toolchain is code, registered under an id that board files name. A part is `parts/<kind>.part.yaml`, its artwork, and a behaviour model only where it speaks a protocol, as the learn design's "Parts as data" sets out. The part file also names its firmware peripheral type (`periph: ws2812`) and its add-pin kind (`pin_part: motion`), so the add-pin flow, the firmware's peripheral list and the simulator use one id.

### CLI, MCP and the agent policy

Every core command has one CLI verb and is open to agents through `omniden_call` at the access level the policy gives it. `board.*` stays the home's real boards and the flasher. `catalog.*` is the board and part catalogue.

| Core command | CLI verb | Agent access |
| --- | --- | --- |
| `catalog.list`, `catalog.board`, `catalog.parts`, `catalog.part` | `omni catalog list`, `omni catalog board ID`, `omni catalog parts`, `omni catalog part KIND` | read |
| `catalog.support` | `omni catalog support BOARD --target T` | read |
| `target.list` | `omni targets` | read |
| `build.toolchains`, `build.run` | `omni build toolchains`, `omni build FILE --board B` | read for the interpreter, setup for a compiler on this computer or the hub |
| `session.open` on a simulator target | `omni session open ID` | read |
| `session.open` on a real board | `omni session open ID --port P` | user only |
| `session.run`, `pause`, `step`, `reset`, `stop`, `close` | `omni session run S` and the rest | read on a simulator target, user only on a real board |
| `session.control`, `session.prop`, `session.measure` | `omni session press S PART`, `omni session set S PART NAME VALUE`, `omni session measure S AT` | read on a simulator target |
| `session.serial` | `omni session send S TEXT` | read on a simulator target, user only on a real board |
| `session.watch` | `omni session watch S` | read |
| `session.runFor` | `omni session run S --for 2s` | read |
| `session.check` | `omni session check S --lesson L` | read on a simulator target, user only on a real board |
| `session.break`, `session.inspect` | `omni session break S FILE:LINE`, `omni session inspect S WHAT` | read on a simulator target |
| `board.flash`, `board.write`, `board.erase` | `omni board flash PORT --artifact A` | user only |
| `sample.list`, `sample.show`, `sample.open` | `omni sample list`, `omni sample show ID`, `omni sample open ID` | read |
| `export.formats`, `export.run` | `omni export SOURCE --format F` | read for formats, user only when it writes a file on this computer |

**Policy by target.** [Approved] `agent_policy.dart` keys a session command by its name and the target of the session it names, so one command table serves both targets and a real board stays the user's. A session the user opened on a real board refuses every agent command with `needs_user`. [Rejected] Separate command names per target (`simsession.*`, `boardsession.*`): it doubles the table for no gain in safety.

**Agent budgets.** An agent's call that advances simulated time keeps today's 5 s of real time (`agentSimRunWall`). An agent may hold two open sessions, and an agent's idle session closes after two minutes, so an agent cannot keep a core busy. `build.run` with a compiler installs only the libraries the catalogue pins, and installing any other library is user only, as it fetches code from the internet.

**MCP tools.** [Approved] Maker commands go through `omniden_call`, `describe_omniden` lists them by access level, and `generate_mcu_firmware` reads its board list from the catalogue. [Rejected] A typed MCP tool per maker verb: thirty more tools crowd an agent's tool list and drift from the command table.

**Parity test.** A test walks every maker command in the table and fails when one has no CLI verb with help text, no policy entry, or, when the app sends it, no constant in a calls class in `lib/api/`.

### Where a session runs

The engine owns every session, wherever the engine runs: in the Android foreground service, in the app on a computer (`InAppRuntime`), on the hub, or in a CLI process. Each session runs on an isolate of its own, a long-lived form of `runIsolated`, so a busy loop never blocks the command table. An interactive session needs an engine that stays up: the app or the hub. Without the hub, `omni session run ID --for 5s --watch` opens, runs, prints and closes inside one CLI process. On Android, frames travel from the service to the screen as engine events, and their cost is measured before the app's own runner is removed.

## Testing

Every feature ends with an automated test. These suites run in normal CI:

1. **Board conformance.** One suite generated over every board in the catalogue and every simulator target its file names. Each capability has a probe: a small sketch, a circuit and the events it must produce. `gpio` blinks an LED and sees its current, `pullup` reads a pressed button, `adc` reads a knob at 1.0 V within the board's ADC curve, `pwm` measures duty and frequency, `i2c` finds a BME280 at its address, `spi` shifts a 74HC595, `uart` echoes a line, `timers` keeps `millis` within 1 % over a simulated second, `interrupts` counts edges, `wifi` joins and fetches the board's own page, `ble` is seen by the simulated phone, `deep_sleep` restarts with its RTC variable kept, `nvs` survives a reset, and `reserved` and `strapping` pins raise their problem. A capability the board lacks must answer `unsupported` with its reason. A probe that passes by doing nothing is a failure.
2. **Chip model against the interpreter.** Every probe and every shipped lesson runs on both targets where both exist, and the serial output and pin history must match. This extends `omniden_engine/test/learn/interp_compare_test.dart` and `omniden_interp/test/conformance_test.dart`, keeping their rule that a known difference is listed with its reason.
3. **Catalogue drift.** CI regenerates the Dart catalogue, the firmware header and the board table in `packages/omniden_sim/FORMAT.md`, and fails on any difference. `firmware/omniden_node/check.sh` compiles against the generated header for every board.
4. **Part fixtures.** Every part file loads, its pins and ranges are valid, its electrical stamp solves, and a model that speaks a bus answers on it.
5. **API parity.** Every maker command has a CLI verb with help text, a policy entry, and a constant in a calls class in `lib/api/` when the app sends it. Every CLI verb's help names a real command.
6. **App flows.** The workbench, lesson and sample flows drive sessions through the engine client in widget tests (`omniden_app/test/flows/C_workbench_flow_test.dart` and its siblings), with no runner of the app's own.
7. **Real boards.** The same conformance probes under `dart test --tags live`, against a board on a port, run only when asked. The native virtual board under `firmware/omniden_node/host` covers the board protocol in normal CI.

## Where the changes land

| Today | Becomes |
| --- | --- |
| `omniden_sim/lib/src/boards/boards.dart` | a view over `omniden_catalog`, then deleted |
| `omniden_interp/lib/src/board.dart` | interpreter facts read from `omniden_catalog` |
| `omniden_app/lib/ui/boards/board_maps.dart` | drawing code over the catalogue's header rows, the tables deleted |
| `omniden_engine/lib/src/devices/board.dart` `boardGpios`, `strappingPins`, `boardPeriphTypes` | read from the catalogue |
| `firmware/omniden_node/omni_core.cpp` capability functions | read the generated `omni_boards.g.h` |
| `FlashCommands.chips`, `firmwareChips`, `sampleBoards`, MCP `_boards` | read from the catalogue |
| `omniden_app/lib/ui/simulator/sim_core.dart`, `sim_host.dart` | `omniden_engine/lib/src/maker/session/`, the app keeps a client |
| `omniden_app/lib/service/arduino_cli.dart` | `omniden_engine/lib/src/maker/toolchain/` |
| `sim.run`, the batch runs in `learn.verify` and `tool/lesson_check.dart` | `session.runFor` |
| the `Simulation` built for `sim.check` and `learn.wiring` | one wiring check on the circuit document |
| `api/isolated.dart`, the `Isolate.run` calls, `IsolateSimHost` | one session isolate runner |
| `learn.flash` | `board.flash` of the lesson's artifact |
| `ui/tools/sample_flash.dart`, `ui/boards/firmware_sheet.dart`, `service/hub_flash.dart` | thin screens over `build.run` and `board.flash` |
| `omniden_app/assets/samples/`, `lib/tools/samples/sample_index.dart` | `samples/` embedded by the engine, `sample.*` |
| `omniden_app/lib/tools/calc/`, `lib/tools/terminal/terminal_text.dart` | engine functions behind `calc.*` and the terminal's serial commands |
| `omniden_app/lib/ui/boards/pin_parts.dart`, the part switches in five UI files | read from the part files |
| `omniden_app/tool/samples.dart`, `sample_sims.dart`, `firmware_assets.dart`, `omniden_engine/tool/lesson_hex.dart` | build entries read from the catalogue |

## Migration plan

Each phase ships on its own and ends with the app, the CLI and every lesson working and every suite passing.

1. **Agreement tests.** A test that loads all nine board tables and asserts they agree on ids, GPIO sets, strapping, reserved, analog, DAC and touch pins, and default bus pins. Known disagreements are listed with their reason, as `conformance_test.dart` does, and the S3's ADC2 is fixed in the simulator. Nothing moves. This proves the drift and guards the next phase.
2. **The catalogue.** `boards/` files, `omniden_catalog` and `tool/embed_catalog.dart`. Each old table becomes a view built from the catalogue, one table per commit, with the agreement tests proving each view gives the old values, and then the hand table is deleted. `catalog.*` commands and `omni catalog`. The firmware reads its generated header, and `check.sh` builds every board with it.
3. **Sessions in the engine.** `SimCore`'s logic moves to `maker/session/`, with `session.*` and the event envelope. The app's `SimHost` becomes a client of `session.*`, and the lesson block, the samples and the workbench draw from session events. `sim.run` and the batch checks run on `session.runFor`, and the wiring checks stop building a `Simulation`. Frame cost through the Android service is measured on a mid-range phone before the app's runner is deleted.
4. **Capabilities.** `catalog.support` with the three layers. The session bar, the pin pickers, the lesson Build button and the flash buttons grey from the engine's answer.
5. **Toolchains.** `arduino_cli.dart` moves into `maker/toolchain/`, with `build.*`, the artifact cache and the hub forwarding. The build scripts and `check.sh` read their targets and core versions from the catalogue.
6. **Real boards as a target.** Sessions on `board:` ports. `board.flash` takes an artifact and its chip from the board file. `learn.flash`, the sample flash screen and the firmware sheet use it, and the chip mapping leaves the widgets. `serial.ports` lists `sim:` ports. The app provides the BOOTSEL drive writer as a link. The ESP lessons' Build step works wherever a compiler is reachable.
7. **Parts as data.** `parts/` files with their firmware and add-pin ids. `boardPeriphTypes` and `PinPart` read from them, and the part artwork code reads part data. This is phase W3 of the learn design, done on the catalogue.
8. **Content and tools.** Samples move to `samples/` with `sample.*`. The calculators and the terminal's text handling move to the engine, and the app's copies, including the second `formatSi` and `resistorBands`, are deleted.
9. **Debugging and instruments.** `session.break` and `session.inspect`, then the instruments of the learn design (W5 and W6) on session events.
10. **Projects and export.** `session.open {project}` and the exporters, built with [projects-and-pcb-design.md](projects-and-pcb-design.md).

## Risks

- Frames from the Android service to the screen may cost more than the app's isolate does today. It is measured on a mid-range phone while the app's runner still exists, and the runner is deleted only once the cost is known.
- Generated firmware code adds a step to the firmware build. The header is checked in and CI fails on a stale one, so a plain arduino-cli build still works.
- Moving nine tables could change a value the app relies on. Each table becomes a view proven equal before it is deleted.
- A new maker command could ship without a policy entry. The parity test fails first.
- The catalogue schema could grow without bound. It starts with exactly the fields the nine tables carry today, and a new field needs a reader.

## Decisions on the open questions

All five were settled on 2026-12-22, with the owner's direction that no board is out of scope.

1. **Frames over the Android service [Approved].** The frame cost is measured first. If the service cannot carry 30 frames a second for twenty parts on a mid-range phone, a screen's session runs on an isolate in the app's process. It runs the engine's session code and is listed by the engine, so the CLI and agents still see and drive it. [Rejected] keeping the app's own runner: it is the split this doc removes.
2. **Built programs for lessons [Approved].** Both. Every lesson and answer is built in the release workflow for every board it lists, into the samples download, so a phone with no compiler flashes them. Wherever a compiler is reachable (a desktop, the hub), `build.run` builds the maker's own code on demand.
3. **The default ESP32-S3 module [Approved].** N16R8, the module the firmware is written for and the one the common S3 kits carry. The board file lists the N8R2 and the no-PSRAM modules as variants, and a variant changes the reserved pins (octal PSRAM takes GPIO 35 to 37).
4. **Debug probes [Approved].** In scope. A probe is a fourth target, `probe:<id>`, for SWD and JTAG boards (Pico and Pico 2 with a debug probe, STM32 with an ST-Link or CMSIS-DAP probe, nRF52, SAMD) and for the built-in USB JTAG of the ESP32-S3, C3 and C6. The debugger runs as a separate process on a desktop or the hub, never inside the app, so its licence never reaches the app binary. It answers `session.break` and `session.inspect` like the simulator targets.
5. **Several boards in one session [Approved].** One project holds one circuit, and one circuit holds any number of boards. A session runs every board in its circuit, and wires between boards (a UART pair, I2C, a shared ground) are nets like any other. Each board gets its own `sim:` serial port.

## Board coverage

Every maker microcontroller board is a catalogue entry: the Arduino AVR, megaAVR and ARM boards, every ESP32 family member and the ESP8266, the RP2040 and RP2350 boards, STM32, nRF52, SAMD, Teensy, ATtiny, the XIAO, Feather and QT Py families, and the 40-pin header of a single-board computer as a GPIO target. A board joins when its file passes the conformance suite.

Each board's simulator path is the most exact one that exists for its chip.

| Chip family | Simulator target | Fidelity |
| --- | --- | --- |
| ATmega328P, ATmega2560, ATmega32U4, ATtiny85 and ATtiny84 | `sim.chip`, the AVR model extended with each chip's ports, timers and memory | `cycle` |
| ATmega4809 (megaAVR 0-series) | `sim.interp` first, `sim.chip` once the AVRxt core and its peripherals are modelled | `source`, then `cycle` |
| RP2040, RP2350, STM32, SAMD, nRF52, Teensy, Renesas RA4M1 | `sim.interp` first, `sim.chip` as a Cortex-M instruction model lands per core | `source`, then `instruction` |
| ESP32 family, ESP8266 | `sim.interp` | `source` |

Every board has a real-hardware target from its flash method in the board file (avrdude, esptool, UF2 drive, bossac, DFU, picotool, the nRF and Teensy loaders, micronucleus) and a probe target where it has SWD or JTAG.
