# One Maker Engine: Implementation

> Status: active, 2026-12-22. Phase 2 of [maker-engine-design.md](maker-engine-design.md) is built: every board table reads the catalogue, and the hand tables are deleted. Phase 3 is built too: every live and batch run is an engine session.

## Phase 2: every board table is a view of the catalogue

Each table below was first proven equal to the hand table it replaces. The catalogue builder's agreement tests compared each hand table with the board files, and passed on the tree before this change. The same tests then ran against the view, so the view equals the old values wherever the old table agreed with the board files. The listed differences were then settled one by one, the hand table was deleted, and the test stayed as a catalogue test that pins the settled values.

| Table | Now reads | Files | Catalogue test |
| --- | --- | --- | --- |
| Simulator `BoardSpec` | `electrical` as `PinFamily`, the header rows, every pin's capabilities as `PinUse`, `adc`, buses, aliases | `omniden_sim/lib/src/boards/boards.dart`, `board_table.dart`, `bench/document.dart`, `bench/diagram_json.dart`, `runner/board_hal.dart`, `tool/board_table.dart`, `FORMAT.md` | `omniden_sim/test/catalog_board_test.dart` |
| Interpreter `Board` | the `interp` block, with the clock, cores, touch, DAC, LEDC and UART defaults from the board file | `omniden_interp/lib/src/board.dart`, `sketch.dart`, `runtime.dart`, `libraries/esp32.dart`, `freertos.dart`, `network.dart` | `omniden_interp/test/catalog_board_test.dart` |
| App `BoardMap`, `boardMapFor` | the edge header rows, `suggest`, `physical.naming`, every id and alias | `omniden_app/lib/ui/boards/board_maps.dart`, `add_pin_page.dart`, `tools/tools_page.dart`, `simulator/breadboard_layout.dart`, `learn/illustrations/pinout_card.dart` | `omniden_app/test/catalog/catalog_agreement_test.dart` |
| Engine `boardGpios`, `strappingPins` | each firmware profile's pins, the kept ones with their `why` | `omniden_engine/lib/src/devices/board.dart` | `omniden_engine/test/catalog/catalog_agreement_test.dart` |
| `FlashCommands.chips` | every `esp_rom` and `stk500` chip in `flash.methods` | `omniden_engine/lib/src/api/flash_commands.dart`, `devices/flash/esp_rom.dart` | the same |
| App `firmwareChips`, `sampleBoards` | `firmware.image` and `release.samples` | `omniden_app/lib/ui/boards/firmware_sheet.dart`, `lib/tools/samples/sample_index.dart` | the app's catalogue test |
| MCP `_boards` | every firmware profile, with the pin text from the generated firmware table | `omniden_engine/lib/src/mcp/omni_mcp.dart`, `omniden_catalog/lib/src/firmware_header.dart` | the engine's catalogue test |
| FQBN lists | `toolchains.arduino` and `firmware.fqbn` | `firmware/omniden_node/check.sh` and `README.md`, `omniden_app/tool/firmware_assets.dart`, `samples.dart` (with `_headerGpios`), `sample_sims.dart`, `omniden_engine/tool/lesson_hex.dart` | `omniden_catalog/test/agreement/fqbn_lists_test.dart` |
| Firmware caps functions | `omni_boards.g.h`, included by `omni_core.cpp` | `firmware/omniden_node/omni_core.cpp`, `omni_core.h`, `omniden_node.ino`, `host/core_test.cpp` | `omniden_catalog/test/agreement/firmware_test.dart` |

`check.sh` reads one `// fqbn <profile>: <fqbn>` line per profile from the generated header, so it needs no Dart. `tool/embed_catalog.dart` writes the header and the firmware README's board, pin and core tables between their markers, and `--check` fails when any of them is stale. `omniden_sim/tool/board_table.dart` writes the board table in the simulator's `FORMAT.md`, and the simulator's catalogue test fails when it is stale.

The interpreter and the simulator now depend on `omniden_catalog`, and the catalogue package no longer depends on either, so the agreement tests that needed them moved into those packages.

## Differences settled

| Difference | Settled as | Test that fails if it comes back |
| --- | --- | --- |
| The NodeMCU's second LED on GPIO 16 | The simulator marks `led` on 16 and 2. The app offers 16 with a warning that it lights the board's LED. | the sim's "the NodeMCU has its second LED on D0", the app's "an LED pin is offered last, with a warning" |
| The C3's ADC2 | `adc2Pins` is `[5]`. ESP-IDF's oneshot driver refuses ADC2 on the C3 unless a build forces it, so the simulator reads 0 there with or without Wi-Fi, with the `adc2_unusable` warning. | "the C3's ADC2 is GPIO 5", "the C3 never reads GPIO 5" |
| Supply pins the simulator's header left out (AGND, the second 3V3 and G pins) | The datasheet answer: the header carries every pin the pinout prints. Each header pin has its side and its place down that side, the bench board is as tall as its longer side, and a wire routes to the pin's own place. | "the Pico headers carry AGND", "the bench board is as tall as its longer header side" |
| The bench board was shorter than its drawing | With the full header the bench board's height matches the app's drawing, so parts below the board sit below it. The relay sample's wire from the breadboard to its module then ran across the Uno's header, so a wire between two parts now keeps off the board and off other nets' wires, laid after the header wires, taking the next line over or going down first. The workbench and simulator goldens and the make dashboard's board count (now 10, with the ESP-01) were regenerated. | `test/simulator/wire_routing_test.dart`, `test/goldens/tools_golden_test.dart` |
| The ADC2 warning gave classic ESP32 advice on the S3 | Worded from the board's own pins: on the S3, "GPIO 11 to 20 fails; use GPIO 1 to 10". The input-only warning is worded the same way. | "the simulated ESP32-S3 reads nothing on ADC2", "the ESP32's ADC2 warning names its own pins" |
| Off-header pins in the simulator | `uses` covers every pin in the file, with the new `reserved` and `radio` uses. | "the pins off the headers carry what holds them" |
| `boardMapFor` resolved five boards by ids of its own | It resolves every id and alias in the catalogue, and draws every board with an edge header row, the ESP-01 among them. | "boardMapFor resolves every id and every alias", "every catalogue board with an edge header row is drawn" |
| LED pins were never offered | An LED pin is offered after every other free pin, with a warning. The ESP-01's two GPIOs are both boot pins, so its board file suggests them and the app offers them with their boot warning. | "an LED pin is offered last", "the ESP-01 is drawn" |
| The firmware offered ESP32 GPIO 37 and 38 | The generated table gives them nothing, as the WROOM-32E module does not bring them out. The MCP pin text is generated from the same table. | "the differences the hand-written profiles had are settled", "the pin text names only GPIOs the board has" |
| The firmware refused the S3's GPIO 45 | A strapping GPIO, offered with the strap bit and the engine's strapping warning, as the ESP32's GPIO 12 is. | the same firmware test, and `testNewProfiles` in `host/core_test.cpp` |
| `FlashCommands.chips` lacked the H2 and the P4 | Both are flash chips, with their ROM chip ids (16 and 18), the P4's bootloader at 0x2000 and each chip's LP watchdog registers, from esptool's `esp32h2.py` and `esp32p4.py`. | "FlashCommands.chips: each chip a board file flashes over serial" |
| The MCP tool lacked the S3 and the ESP-01 | Every firmware profile is offered. | "offers every firmware profile" |
| The S3's taken-pin words | The engine's refusal uses the board file's `why` ("the module's octal PSRAM"). | `test/devices/board_gpio_test.dart` |

## Catalogue commands

`catalog.list {family?, simulate?, firmware?}`, `catalog.board {id}` and `catalog.support {board, capability?, pin?, wifi?}` live in `omniden_engine/lib/src/api/catalog_commands.dart`, each a read entry in `agent_policy.dart`, with `omni catalog list|board|support` in `lib/src/cli/catalog_cli.dart` and `CatalogCalls` in the app. An agent reaches them through `omniden_call`. One capability's answer is `support: {ok, why}`, so the reply's own `ok` stays the command's. `catalog.support` answers the board layer. The target and device layers are phase 4. `test/catalog/catalog_commands_test.dart` drives all three from the engine, the CLI and MCP.

## SPI idle clock

The simulator's SPI bus set the clock only at each bit's edges, so before the first byte of a mode 2 or 3 transfer the line was still low and the first leading edge never showed. `Simulation._spiByte` now sets the clock to its idle level before the first edge, and in modes 1 and 3 starts the byte half a bit later, so the line settles first. `test/learn/spi_trace_interpreted_test.dart` reads the lesson trace in modes 2 and 3 and fails without the fix.

## Firmware builds and the size gate

The Nano is a firmware profile of its own (`nano`, `BOARD_NANO`), with the Uno's pins plus A6 and A7 as analog-only GPIO 20 and 21, and its own image (`nano.hex`). Its board file lists both bootloader builds (`arduino:avr:nano:cpu=atmega328` and `cpu=atmega328old`), which the pinned `arduino:avr` 1.8.8 core caps at 30720 bytes, 1536 fewer than the Uno's 32256. The full firmware is 31616 bytes. The Nano's build leaves out the RC522 NFC driver, the one feature its board file names under `leave_out` with its reason. That saves about 1.8 KB, and a tag reader by a computer the Nano is tethered to is the least use of its flash. `embed_catalog` turns `leave_out` into `#define OMNI_HAS_RC522 0` under `ARDUINO_AVR_NANO` in `omni_boards.g.h`, which `omni_core.h` now includes first, and writes the reason into the firmware README's leave-out table. The safety checks are the same code on every build: pin capabilities, peripheral and bus checks, the line limit and the settings checks. A Nano build refuses an RC522 with "this board's firmware has no driver for that type", leaves it out of `periphTypes`, and drops one kept in flash by a fuller build. On AVR, a pin past `NUM_DIGITAL_PINS` (A6, A7) gets no `pinMode`, as there is no digital pin behind it. `MAX_PINS` on the small boards is 22 so A6 and A7 fit.

`check.sh` builds one target per `// fqbn <profile>:` line of the generated header, which lists every target every supported board's firmware block names, each once. Each build is compiled with `--format json` and passed through `size_gate.sh`: the program against the board's `upload.maximum_size` and the globals against `upload.maximum_data_size`, as arduino-cli measures them. A build arduino-cli stops for its size is reported from its log and fails, and so does a board with a limit and no size report. The ESP8266 core sets no `upload.maximum_size`, so its builds are held to what the core's own size step reports, with the globals still against `upload.maximum_data_size`. The native core tests run three ways: full, `OMNI_SMALL`, and `OMNI_SMALL` without the RC522, as the Nano builds.

Every board against its limits, on the pinned cores under `~/scratch/arduino-pinned`:

| Profile | Target | Program | Globals |
| --- | --- | --- | --- |
| esp8266 | `esp8266:esp8266:nodemcuv2` | 314000 of 1048576 (the core's layout) | 46944 of 81920 |
| esp01 | `esp8266:esp8266:generic:eesz=1M` | 314000 of 1048576 (the core's layout), and under the 500000 byte update slot | 46932 of 81920 |
| esp32 | `esp32:esp32:esp32` | 1058145 of 1310720 | 62956 of 327680 |
| esp32s3 | `esp32:esp32:esp32s3:CDCOnBoot=cdc,...` | 1025870 of 3145728 | 63680 of 327680 |
| nano | `arduino:avr:nano:cpu=atmega328` | 29828 of 30720 | 985 of 2048 |
| nano | `arduino:avr:nano:cpu=atmega328old` | 29828 of 30720 | 985 of 2048 |
| pico_w | `rp2040:rp2040:rpipicow:flash=2097152_1048576` | 444524 of 1044480 | 84448 of 262144 |
| uno | `arduino:avr:uno` | 31616 of 32256 | 1005 of 2048 |

The Uno's and Nano's globals also stay under the check's own 1100 byte limit. Built against the Nano's limits with the RC522 kept, the Uno profile is 31616 of 30720 bytes and the gate fails it. `test/agreement/size_gate_test.dart` runs `size_gate.sh` on reports that fit, pass a limit, were stopped for size, carry no report, and come from an ESP8266 build.

## Interpreter and simulator facts that were board ids

| Was | Now reads | Values |
| --- | --- | --- |
| `Serial1` on every non-AVR board, `Serial2` on `esp32`, `esp32s3` and the RP2 boards | `interp.serial_ports`, the core's hardware serial objects (`SOC_UART_NUM` on the ESP32 cores, which the ESP32 core's `HardwareSerial.h` keys `Serial1` and `Serial2` on) | `[0]` on the AVR boards, `[0, 1, 2]` on the ESP32, S3 and Pico W, `[0, 1]` on the C3 and ESP8266 |
| LEDC timer groups on `esp32` | `pwm.groups` | 2 on the ESP32, 1 elsewhere |
| `touchRead` 32 bits on `esp32s3` | `interp.touch_bits`, `touch_value_t` (uint16 on touch sensor version 1, uint32 on version 2, from the core's `esp32-hal-touch.h`) | 16 on the ESP32, 32 on the S3 |
| no ext0 wake on `esp32c3` | `interp.deep_sleep_wakeups` | ESP32 and S3 `[timer, ext0, ext1, touch, ulp]`, C3 `[timer, gpio]` |
| `SOC_GPIO_PIN_COUNT` 22, 49 or 40 by id | the highest GPIO in the board file plus one | 40, 49, 22 |
| `analogSetWidth` on `esp32` only | `interp.adc_widths` (the core declares it only under `CONFIG_IDF_TARGET_ESP32`) | `[9, 10, 11, 12]` on the ESP32 |
| the ESP8266 OTA port and web server by `esp8266` and `d1_mini` ids | the chip family | |
| the simulator's touch wake direction by `esp32s3` | `touch.rises_with_finger` | |
| the simulator's A0 divider by the `esp8266-3v3` pin family | `adc.input_ohms` | 320000 on the ESP8266 boards |

`omniden_interp/test/catalog_board_test.dart` holds each interpreter board's facts to its board file and pins the values the id switches gave (which boards compile `Serial1` and `Serial2`, `analogSetWidth` and ext0, `SOC_GPIO_PIN_COUNT`, the touch width and the LEDC groups). The simulator's catalogue test checks the A0 divider on the NodeMCU and the D1 mini and its absence on the ESP32. The board ids left in `diagram_json.dart` name the boards of the external diagram format, which is that format's vocabulary, not a board fact.

## Phase 3: sessions in the engine

Every run of a program is a session the engine owns, in `omniden_engine/lib/src/maker/session/`:

- `session_spec.dart`: the circuit, the program and the target, `sim.chip` or `sim.interp`, fixed when the session opens. The target is the one asked for when the board and the program allow it, else the most exact one: the chip model for a compiled program on a board that has one, the interpreter for source. A real board as a target answers `unsupported`.
- `session_core.dart`: what the app's `SimCore` did, moved: the run, pause, step (by ms, or by instruction on the chip model), reset, stop, speed, controls, properties, serial, network actions, pin watches and the batch `runFor`. It turns what happens into events.
- `session_runner.dart`: an isolate per session (`IsolateSessionRunner`), or the caller's isolate (`LocalSessionRunner`), where a test's fake time drives it. Both run one loop. `runOnSessionIsolate` is the one-shot form for batch runs, and replaces `api/isolated.dart` and the `Isolate.run` calls in `learn.trace`, `learn.verify` and `project.test`.
- `session_event.dart`: the one envelope, `{event: session.event, session, seq, t, kind, data}`, with the kinds `state`, `pin`, `part`, `serial`, `net`, `problem`, `check`, `frame` and `error`. `seq` counts up by one per session. Frames go out only at the rate the subscriber asks for with `frames`, on a steady beat. A screen that takes frames turns `part` events off, as each frame carries every part.
- `session_commands.dart`: the `session.*` commands below, the agent budgets, and `runSpecFor` and `runCheckOnSession` for batch runs.

| Core command | CLI verb | Agent access |
| --- | --- | --- |
| `session.open` | `omni session open SOURCE` | read on a simulator target, user only on a real board |
| `session.list` | `omni session list` | read |
| `session.run`, `pause`, `step`, `reset`, `stop`, `close` | `omni session run S` and the rest | read |
| `session.input` | `omni session press S PART`, `release S PART`, `set S PART NAME VALUE` | read |
| `session.prop` | `omni session prop S PART NAME VALUE` | read |
| `session.serial.write` | `omni session send S TEXT` | read |
| `session.net` | `omni session fetch S URL`, `publish S TOPIC PAYLOAD`, `ble S connect` | read |
| `session.watch` | `omni session watch S [--frames N] [--pins D13]` | read |
| `session.speed` | `omni session speed S [TIMES] [--measure]` | read |
| `session.runFor` | `omni session run S --for 2s [--watch]` (S or a SOURCE), `omni session check S` | read, with the 5 s budget |

A SOURCE is a circuit file, a stored circuit (`c3`) or a lesson (`uno-06`). With no hub running, `omni session run SOURCE --for 2s --watch` opens, runs, prints and closes in one process. An agent reaches every session command through `omniden_call`. It may hold two sessions, and each closes after two idle minutes. Any session command with a `board:` or `probe:` target or a `port` is refused with `needs_user`.

`sim.run` resolves its circuit and program and runs `runSpecFor`, the batch run `session.runFor` runs. `learn.verify` and `project.test` run their checks with `runCheckOnSession`, and `runCheckInSimulator`, `runCheckOnInterpreter` and `traceLessonPins` build their simulation through `SessionCore`, so `tool/lesson_check.dart` and the lesson tests run on the session code too. `sim.check` and `learn.wiring` read `circuitProblems` (`maker/wiring_check.dart`), which builds the wiring and runs the static checks with no simulation.

The app holds no runner. `SessionSimHost` (`ui/simulator/sim_host.dart`) opens a session in the engine the app reaches and reads its events off the engine's event stream, and `SimController` sends every control through `SessionCalls` (`lib/api/session_calls.dart`). The lesson block, the samples, the full-screen simulator and the workbench all go through it. `sim_core.dart` and `IsolateSimHost` are deleted. `LocalSimHost` is a `SessionSimHost` over `LocalSessions`, the engine's session commands on the test's own isolate.

### Frame cost through the Android service

Measured with `integration_test/session_service_test.dart` in a profile build on an emulator (Pixel 10 Pro image, host GPU), the engine in the connectedDevice service, the workbench running a 20-part bench (ten LEDs and ten resistors, five driven by the program) at 30 frames a second. Each path ran twice, in turn, for 10 s after a 3 s warm-up.

| Path | Session frames a second | Bytes a frame | UI frame avg, p99 | UI build avg, p99 | UI frames over 16.7 ms |
| --- | --- | --- | --- | --- | --- |
| Service, round 1 | 30.0 | 2876 | 4.3, 7.3 ms | 0.2, 1.0 ms | 0.0% of 601 |
| App isolate, round 1 | 29.7 | 2875 | 4.4, 7.8 ms | 0.2, 1.0 ms | 0.0% of 599 |
| Service, round 2 | 29.9 | 2876 | 4.2, 6.3 ms | 0.2, 0.9 ms | 0.0% of 602 |
| App isolate, round 2 | 29.5 | 2875 | 4.3, 7.3 ms | 0.2, 1.1 ms | 0.0% of 601 |

The service delivers the 30 frames a second asked for, and the screen's isolate spends 11 to 12 microseconds reading each one back from its JSON text, 0.3 ms a second. The screen kept every frame inside 16.7 ms on both paths, with the same build time. An earlier run on the same emulator saw the raster time swing between 3.4 and 16.5 ms on both paths alike, which is the emulator's GPU, not the path. The service carries 30 frames a second without dropping UI frames, so the app's runner is gone and the in-app fallback of the design's first decision is not needed.

### Tests

- `omniden_engine/test/maker/session/session_test.dart`: the lifecycle on both runners, every event kind, sequence numbers, frame rates, the network, checks, `runFor` on an open session and headless, target refusals, and the agent limit and idle close.
- `target_conformance_test.dart`: every simulated Uno lesson on `sim.chip` and `sim.interp` through the session code, with the same check result, the same serial output and its pins moving alike. The one known pin difference is listed with its reason.
- `session_isolate_test.dart` (moved from `isolated_test.dart`), `test/maker/wiring_check_test.dart`, `test/cli/session_cli_test.dart` (every verb through a hub, and headless with no hub) and `test/mcp/session_mcp_test.dart`.
- The app's `test/simulator/session_controls_test.dart` (every control of the block and the controller is a session command) and `test/workbench/workbench_session_test.dart` (the workbench on a real engine: run, press, pause and step go through `session.*`, the engine lists the session, and a command from outside drives what the screen shows).
- `integration_test/session_service_test.dart` on the emulator: the workbench's run, pause, step and press through the service, and the frame cost.

## Left

- `board.flash` opens an STK500 port at 115200 baud, so it has never answered a Nano's old bootloader at 57600, which the Nano's board file lists as its second flash method. Passing the method's baud through is a follow-up. arduino-cli uploads both builds at their own speeds.
- `catalog.support` with a target and the device layer, and the app greying controls from it, are phase 4. A session answers its target's own capabilities on `session.open` until then.
- `session.measure`, `session.check` as its own command, `session.break` and `session.inspect`, and `sim:` ports in `serial.ports`, are later phases. A lesson check on a session runs through `session.runFor {check: true}`.
- The screens still build the circuit's wiring on their side with `omniden_sim`, for net numbers and pin names in the drawing.
