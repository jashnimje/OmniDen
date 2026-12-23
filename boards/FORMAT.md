# Board file format

> Status: format 1, 2026-12-22. Read by `packages/omniden_catalog`, which embeds every file here and generates the firmware pin table from them. Design: [docs/design/maker-engine-design.md](../docs/design/maker-engine-design.md).

One file per board, `boards/<id>.board.yaml`, describes everything Omni Den knows about that board: what it is, how it is built and flashed, what each pin can do, how it looks on a bench, and how the simulator runs it. The simulator, the interpreter, the app's drawings, the flasher, the build tools, the firmware and the agent tools all read it through `omniden_catalog`. A field exists only because one of them reads it, or because a maker needs it to wire the board safely.

After adding or changing a file, run from `packages/omniden_catalog`:

```sh
dart run tool/check_boards.dart my_board.board.yaml
dart run tool/embed_catalog.dart
dart test
```

The first checks one file, with the boards it inherits from, against the format and the conformance rules. The second writes `lib/src/built_in_catalog.g.dart` and `firmware/omniden_node/omni_boards.g.h`. CI runs it with `--check` and fails when either is stale.

## Rules the loader checks

A file that breaks any of these does not load, and the error names the file and the field.

1. Every key is one this document lists. A misspelt key is an error, not ignored.
2. `id` is lower snake case, unique, and the file's name. No alias equals another board's id or alias.
3. Every GPIO on a header row, on a bus, in `leds`, in `buttons`, in `debug`, in `pin_aliases` and in `suggest` is in `pins`, and no GPIO is named by two keys of `pins`.
4. Every board capability is backed by the facts it needs: `adc` by an `adc` block and an analog pin, `dac` by a `dac` block and a DAC pin, `touch` by a touch pin, `pwm` by a PWM pin, `i2c`, `spi` and `uart` by a bus of that kind, `wifi`, `ble`, `bt_classic`, `thread`, `zigbee` and `lora` by that radio, `psram` by `memory.psram_kb`, and `eeprom` by `memory.eeprom_bytes`. A pin fact with no board capability behind it is an error too.
5. An analog pin names its ADC unit and channel, and the unit is listed under `adc.units`.
6. A `reserved` pin says why.
7. `digital` and `input_only` are never on one pin.
8. A board the firmware supports names its profile. A board it does not support says why.
9. A board with an interpreter path ready carries the full `interp` block. A chip path names its model.
10. `source` is one `https` URL to the vendor's own page or datasheet for this board.
11. Each header row states its `count`, and lists exactly that many pins.
12. A physical fact (`size_mm`, `pitch_mm`, `row_spacing_in`, `breadboard`) the file leaves out is listed in `unverified`.

## Conformance

`test/conformance_test.dart` runs every board through these on top of the loader, and `tool/check_boards.dart` reports them per file:

1. Every pin a bus, an LED, a button or a header names is in `pins`.
2. Bus defaults sit on pins that can carry them: I2C, SPI MOSI, SCK and SS, and UART TX on a `digital` pin, SPI MISO and UART RX on a `digital` or `input_only` pin, and none on a pin the board keeps for itself.
3. Each header row lists the pin count it states.
4. No two pins share a port name.
5. At least one toolchain builds for the board, and at least one flasher puts a program on it.
6. Each `unverified` entry names a key of this format.
7. The pins marked `serial` are exactly the TX and RX of the console UARTs.
8. No pin in `suggest` is one the board keeps for itself.
9. The board has C type widths, from its toolchain or its own `interp` block, or lists `interp` as unverified.

## Never invent a value

A value no primary source confirms is either left out or carried with its key in `unverified`. Leave a field out when nothing gives a value. Carry it and list it when a secondary source gives one. The conformance suite prints every board's unverified keys, so the list of what is still to be checked is one test run away.

## Top level

| Key | Required | Meaning |
| --- | --- | --- |
| `format` | yes | `1` |
| `id` | yes | Lower snake case. What every command, circuit and lesson calls the board. |
| `name` | yes | The board as a maker reads it on the box: `ESP32-S3 DevKitC-1`. |
| `aliases` | no | Other ids that resolve to this board, from older tables, describe replies and research notes (`picow`, `esp32-s3`, `raspberry-pi-pico-w`). |
| `vendor` | yes | Who makes the board. |
| `inherits` | no | Another board's id. This file then holds only what differs, for a second module or revision of one board. |
| `source` | yes | The vendor URL the facts were checked against. |
| `sources` | no | Further URLs for facts the main source does not carry. |
| `unverified` | no | Dotted keys (`physical.size_mm`, `flash.usb`) no primary source confirmed. |
| `notes` | no | Gotchas a maker hits on this board, one line each. |
| `mcu` | yes | The chip. |
| `module` | no | The module the chip sits on, with its variants. |
| `memory` | no | Flash, RAM, PSRAM and EEPROM sizes. |
| `power` | yes | Logic and supply voltages. |
| `electrical` | no | How a pin drives and loads a circuit, for the simulator's solver. |
| `capabilities` | yes | Board-level capabilities. |
| `radios` | no | Each radio and what it is. |
| `adc`, `dac`, `touch`, `pwm` | when the capability is there | Facts about each peripheral. |
| `buses` | no | Default I2C, SPI and UART pins. |
| `pins` | yes | Every GPIO the board has, on a header or not. |
| `pin_aliases` | no | Extra upper case names for GPIOs in a circuit: `D9`, `A0`. |
| `leds`, `buttons` | no | Parts on the board. |
| `physical` | yes | The headers and the board's size. |
| `toolchains` | yes, one at least | How each toolchain builds for the board. |
| `flash` | yes, one method at least | How a program gets onto the board. |
| `debug` | no | SWD and JTAG. |
| `simulate` | yes | How Omni Den simulates it. |
| `interp` | when an interpreter path is ready | What changes how a sketch runs. |
| `firmware` | yes | Whether the Omni Den firmware runs on it. |
| `release` | no | Which release builds include the board. |
| `suggest` | no | GPIOs to offer first for each kind of part. |

### Inheriting

A board with `inherits` takes every key of its parent except `id`, `name`, `aliases`, `source`, `sources`, `notes`, `simulate`, `firmware` and `release`, which it gives for itself. `pins` and `interp` merge one level deep: an entry under the same key in the child replaces the parent's. Every other key the child gives replaces the parent's whole. The parent's `unverified` keys carry into the child, apart from those under a block the child gives itself.

A module variant, such as an S3 board with another flash and PSRAM, inherits from its base board and lists only its pins, memory, module and build options.

### `mcu`

| Key | Meaning |
| --- | --- |
| `part` | The chip's part name: `ESP32-S3`, `ATmega328P`, `RP2040`. |
| `chip` | The chip id the flasher and the firmware family use: `esp32s3`, `atmega328p`, `rp2040`. |
| `family` | `avr`, `megaavr`, `esp32`, `esp8266`, `rp2`, `stm32`, `nrf52`, `samd`, `sam`, `renesas`, `nxp`, `ch32v`, `linux`, `other`. |
| `arch` | `avr`, `xtensa`, `riscv`, `arm`, `other`. |
| `core` | The CPU core: `Xtensa LX7`, `Arm Cortex-M0+`. |
| `cores` | How many. |
| `clock_mhz` | The rated clock. The interpreter's `getCpuFreqMHz` gives this. |
| `stepping` | The silicon stepping boards ship with, where it changes what works (`A2`). |
| `errata` | `[{id, stepping, note}]`: chip errata a maker hits, such as the RP2350 A2's E9, where an input with its pull-down latches. |

### `module`

`id` and `part` name the module this file describes (`n16r8`, `ESP32-S3-WROOM-1-N16R8`). `variants` lists the other modules the board ships with, each `{id, part, board, note}`, where `board` is the id of the file that covers it, or absent when no file does yet.

### `memory`

`flash_kb`, `sram_kb`, `psram_kb` and `eeprom_bytes`, each a whole number. `eeprom_bytes` is a real EEPROM only: a core that emulates one in flash says so in `interp.eeprom_bytes`.

### `power`

| Key | Meaning |
| --- | --- |
| `logic_volts` | The GPIO level, 3.3 or 5. |
| `vin_volts` | What the VIN or VSYS pin measures when the board runs from USB. |
| `input_volts` | `[min, max]` the board takes on VIN. |
| `five_volt_tolerant` | `true` when its inputs take 5 V. A pin that differs says so itself. |

### `electrical`

The simulator's pin model, from the chip datasheet's output curves: `family` (an id shared by boards with the same pins, such as `esp32-3v3`), `output_ohms`, `rated_ma`, `max_ma`, `pull_up_ohms`, `pull_down_ohms` (absent on a chip with no pull-downs) and `max_input_volts` (absent when a pin takes its supply plus 0.5 V). Give it only for a board the simulator runs.

### Board capabilities

`gpio`, `adc`, `dac`, `pwm`, `touch`, `i2c`, `spi`, `uart`, `timers`, `interrupts`, `wifi`, `ble`, `bt_classic`, `thread`, `zigbee`, `lora`, `ethernet`, `can`, `i2s`, `deep_sleep`, `nvs`, `eeprom`, `usb_native`, `psram`, `pio`, `rtc`, `sdio`, `sd_card`, `hid`, `camera`, `display`, `nfc`, `usb_host`. `omni_firmware` is never written here: the catalogue answers it from the `firmware` block.

### Maker capabilities

A board file never lists these. They are the controls the maker steps touch, and `catalog.support` answers each at three layers: the board (this file), the target the program runs on, and the device running the engine (`platform_parity.dart`). The answer is `{ok, why, layer}`, with `layer` the first of `board`, `target` and `device` that says no. `MakerCap` in `omniden_catalog/lib/src/vocab.dart` is the list.

| Step | Capabilities | What the board layer reads |
| --- | --- | --- |
| Run | `run`, `pause`, `step_instruction`, `step_ms`, `reset`, `speed` | On `sim.chip` or `sim.interp`, a ready `simulate` path to it. With no target, any ready path. `run` on a real board needs a flasher, and on a probe a `debug` port |
| Inputs | `input_press` (a button), `input_toggle` (a switch), `input_range` (a knob, a light level), `input_text` (text a part sends) | The same as the run step |
| Serial | `serial` (the program's own port), `serial_monitor` (watching it from the app) | `uart` or `usb_native` |
| Network | `wifi`, `ble`, `mqtt`, `http` | `wifi` and `ble` as board capabilities. `mqtt` and `http` need `wifi` or `ethernet` |
| Peripherals | `gpio`, `adc`, `dac`, `pwm`, `touch`, `i2c`, `spi`, `uart`, `i2s`, `can` | The board capability of the same name |
| Toolchain | `build`, `flash`, `debug` | `build`: a `toolchains.arduino` block. `flash`: a `flash` method Omni Den writes itself, `esp_rom` or `stk500` with a `chip`, or `uf2` on the `RPI-RP2` drive. `debug`: a `debug` block with `swd` or `jtag` |

The targets are `sim.chip`, `sim.interp`, `board:PORT` and `probe:ID`. A real board and a probe answer what they are declared to do before their sessions are built: a real board runs, resets, prints serial and flashes, but has no pause, stepping or speed, and the app works no part on it. A probe adds pause and stepping by instruction, and debugging.

### `radios`

A map from radio (`wifi`, `ble`, `bt_classic`, `thread`, `zigbee`, `lora`) to one line on what it is: `wifi: 802.11 b/g/n, 2.4 GHz`.

### `adc`

| Key | Meaning |
| --- | --- |
| `bits` | The converter's resolution: 10 on the AVR, 12 on most ESP32 chips, 13 on the S2. |
| `units` | Each unit by number, and whether it reads with Wi-Fi on: `ok`, `blocked_by_wifi` (Wi-Fi shares it, so a read can fail while Wi-Fi is up: the classic ESP32's, the S2's and the S3's ADC2), or `unusable` (the chip's errata say not to use it: the C3's ADC2). |
| `attenuation` | A list of `[dB, volts that read 0, volts that read full scale]`, in the order of the core's attenuation codes. |
| `default_attenuation` | The index of the attenuation a sketch starts at. |
| `full_scale` | The volts that read full scale, for a converter with one fixed range. Use either this or `attenuation`. |
| `input_ohms` | The load an analog header pin puts on a circuit where the board scales it down for the converter: 320000 for the NodeMCU's 220 kOhm over 100 kOhm on A0. The simulator puts it between the pin and ground. |

A pin on a unit that is `blocked_by_wifi` has the derived flag `analog_no_wifi`, which the catalogue answers from `adc.units`. It is never written on a pin.

### `dac`, `touch`, `pwm`

- `dac: {bits: 8}`.
- `touch: {rises_with_finger: true}` on chips where a finger raises the reading (the S2 and S3); the ESP32's falls.
- `pwm: {kind, channels, max_bits, groups}`, where `kind` is `ledc` (the ESP32 family), `timer`, `slice` (RP2) or `software`. `groups` (default 1) is how many groups the channels split into, each with timers of its own: 2 on the classic ESP32, whose LEDC has a high and a low speed group.

### `buses`

```yaml
buses:
  i2c: [{sda: 8, scl: 9}]
  spi: [{mosi: 11, miso: 13, sck: 12, ss: 10, ss_output: false}]
  uart: [{port: 0, tx: 43, rx: 44, console: true}, {port: 1, tx: 16, rx: 15}]
```

The first entry of each kind is the core's default (`Wire`, `SPI`). `ss_output: true` marks an SPI master that must keep its SS pin an output (the AVR). A UART's `port` is the core's `Serial` number. `console: true` marks a console UART: the UART a computer reaches the board over by default. That is the UART wired to the board's USB serial bridge or its debugger's virtual COM port (the Uno's 16U2, a Nucleo's ST-LINK, the micro:bit's interface chip), or, on a board no USB serial path reaches, the UART its bootloader or system console uses (the ESP-01, the Pro Mini, the ESP32-CAM, the Blue Pill's ROM loader, a Raspberry Pi's login console). A board whose USB connector goes to the chip's own USB has no console UART: its UART pins are free GPIOs, and the ESP chips' boot log on UART0 is noted, not marked. The pins of every console UART, and only those, carry `serial`, which the firmware never offers. A bus pin may sit on no edge header at all, only on the ICSP header or on back pads: its row then says so with `location`.

### `pins`

A map from GPIO to what that pin can do. The key is:

- the GPIO number as the board's Arduino core numbers it: `13`;
- an inclusive range, `"26-32"`, for pins that share every fact;
- a port name, for a pin the core numbers by port, or a pin the core gives no number at all (a SAMD board's USB pins, an RA4M1's debug pins). Three forms are taken: `PA0` to `PZ31`, the nRF `P0.13`, and the Renesas `P000` to `P915`. Each counts 32 to a port from its own base, so it never meets a core number: `PB5` is 1037, `P1.02` is 2034 and `P501` is 3161. Every other reference to the pin (a bus, a header entry, a button) may then use the same name.

A pin listed in a range and alone takes the union of both. Two single keys for one GPIO, such as `7` and `PA7`, are an error.

The value is either a list of pin capabilities or a map:

| Key | Meaning |
| --- | --- |
| `caps` | The pin capabilities. |
| `adc` | `[unit, channel]`. |
| `touch` | The touch channel number (`T3` is 3). |
| `dac` | The DAC channel number (`DAC1` is 1). |
| `port` | The chip's own name for the pin, `PB5`, when the key is the core's number. |
| `why` | One line on a strapping, reserved, flash or radio pin: what it does at boot, or what holds it. |
| `five_volt_tolerant` | `true` or `false` where the pin differs from `power.five_volt_tolerant`, such as the STM32F411's PA0 and PB5, which take 3.3 V only. |
| `max_ma` | The most current the pin sources or sinks, where it is below the chip's usual limit (the STM32's PC13 to PC15). |
| `wired_to` | A part on the board the pin is wired to: a solder bridge, the debugger's serial port, a radio module's own pin, an LED matrix, a speaker. |

```yaml
pins:
  1: {caps: [digital, pullup, pulldown, analog, touch, pwm, servo], adc: [1, 0], touch: 1}
  "26-32": {caps: [flash], why: the module's SPI flash, not on the headers}
  45: {caps: [digital, pullup, pulldown, pwm, servo, strapping], why: "high at boot picks 1.8 V flash, which stops this 3.3 V module"}
  PA0: {caps: [digital, analog, pwm], adc: [1, 0], five_volt_tolerant: false}
```

A YAML flow map ends a value at a comma, so quote any value that holds one.

Pin capabilities: `digital` (input and output), `input_only`, `pullup`, `pulldown`, `analog`, `dac`, `touch`, `pwm`, `servo`, `strapping` (read at boot to pick how the chip starts, with `why` saying what it picks), `reserved` (the board keeps it for itself), `flash` (wired to the flash or PSRAM), `radio` (wired to the radio module), `serial` (a pin of a console UART, as `buses` defines it, and nothing else), `usb` (the chip's own USB pins), `led` (an LED on the board).

An analog pin with no `digital` and no `input_only` reads analog only, as the Nano's A6 and A7 and the ESP8266's A0 do.

### `pin_aliases`

Names a circuit may use for a GPIO beyond its header label, upper case: `{D0: 0, A0: 14}`.

### `leds` and `buttons`

```yaml
leds: [{gpio: 38, kind: rgb, active: high, note: GPIO 48 on v1.0 boards}]
buttons: [{name: BOOT, gpio: 0}, {name: RST}]
```

`kind` is `plain` or `rgb` (an addressable one-wire LED). `active` is the level that lights it. `enable_gpio` names a GPIO that powers the LED and must be driven first. An LED wired to the radio and not to a GPIO, as on the Pico W, gives `radio_pin` in place of `gpio`.

### `physical`

| Key | Meaning |
| --- | --- |
| `size_mm` | `[length, width]`. |
| `pitch_mm` | The header pitch, 2.54 on almost every board. |
| `row_spacing_in` | The distance between the two long header rows, in inches. |
| `breadboard` | `{straddles, free_holes: [left, right]}`: whether the board sits across the centre channel of a standard breadboard, and how many holes stay free beside it on each side of a 5-hole column. |
| `usb` | Where the USB socket is as the rows are drawn: `top` or `bottom`. |
| `naming` | How wiring text names a pin: `numbered` (by the board's own pin number), `sides` (header side and place) or `printed` (by the label printed beside it). |
| `label` | The label of a bare GPIO entry, with `{gpio}` for its number or `{port}` for its port name: `IO{gpio}`, `GP{gpio}`, `{port}`. |
| `rows` | The headers. |

Each row is `{id, side, count, start, step, location, pins}`. `side` is `left`, `right`, `top` or `bottom`. `count` is the number of pins the row has, gaps aside. `location` is `edge` (the default), `icsp`, `back` (pads on the underside) or `connector` (a JST, Qwiic or debug connector). Pins are numbered from `start` (default 1) by `step` (default 1), top to bottom as drawn, so the Pico W's right row is `start: 40, step: -1`. Each entry in `pins` is one of:

- a GPIO number or port name, labelled by `physical.label`;
- `{gpio: 43, label: TX}` for a GPIO with its own label;
- `{label: 5V, power: 5v}` for a supply pin, `power` being `gnd`, `3v3`, `5v` or `vin`;
- `{label: EN}` for any other pin;
- `{gap: true}` for a space in the row, which takes no number.

### `toolchains`

```yaml
toolchains:
  arduino:
    package: esp32:esp32
    version: 3.3.13
    index: https://espressif.github.io/arduino-esp32/package_esp32_index.json
    fqbn: esp32:esp32:esp32s3
    artifact: bin
    char_signed: true
  platformio: {platform: espressif32, board: esp32-s3-devkitc-1}
  micropython: {firmware: ESP32_GENERIC_S3}
  circuitpython: {board: espressif_esp32s3_devkitc_1_n8r8}
  sdk: {name: esp-idf, target: esp32s3}
```

`fqbn` is the board's plain build target, with the options this board needs (`PSRAM=opi`, `FlashMode=qio` for an octal PSRAM module). Options a particular build adds (the firmware's partition scheme, a sample's) belong to that build. `artifact` is `hex`, `bin`, `uf2`, `elf` or `zip`. `index` is absent for a core the board manager ships with. `char_signed` says whether plain `char` is signed with that toolchain's compiler, on `arduino`, `platformio` and `sdk` alike, and must match the widths table under `interp`. `pin_numbering` is `gpio` or `board` for a core that numbers a sketch's pins either way (the Nano ESP32's). A toolchain with no build for the board is left out.

Core versions as pinned on 2026-12-22: `arduino:avr` 1.8.8, `arduino:megaavr` 1.8.8, `esp32:esp32` 3.3.13, `esp8266:esp8266` 3.1.2, `rp2040:rp2040` 6.5.0, `STMicroelectronics:stm32` 3.1.0, `teensy:avr` 1.62.0, `adafruit:samd` 1.7.17 (from Adafruit's board index, `https://adafruit.github.io/arduino-board-index/package_adafruit_index.json`). arduino-esp32 4.0.0 changes its APIs, so moving to it is a later change of its own, with every ESP32 board and the firmware rebuilt.

### `flash`

```yaml
flash:
  methods:
    - {method: esp_rom, chip: esp32s3, baud: 921600, entry: auto_reset, address: "0x0"}
    - {method: dfu, entry: touch_1200, rescan: true, tool: dfu-util}
  bootloader: Hold BOOT and press RST, or let the USB bridge pulse it.
  usb:
    - {id: "303a:1001", port: native, mode: both, what: USB Serial/JTAG, note: the same id in the ROM loader and a running sketch, so tell them apart by probing}
    - {id: "10c4:ea60", port: bridge, what: CP2102N USB to UART bridge}
```

One entry per upload path. Each method takes:

| Key | Meaning |
| --- | --- |
| `method` | `esp_rom`, `stk500` (avrdude `arduino`, optiboot), `stk500v2` (avrdude `wiring`), `avr109` (Caterina), `updi`, `isp`, `uf2`, `picotool`, `bossac`, `dfu`, `openocd`, `stlink`, `jlink`, `cmsis_dap`, `nrfutil`, `halfkay` (Teensy), `micronucleus`, `mass_storage` (a debugger's drive, such as the Nucleo's), `sdi` (WCH-LinkE's one-wire debug), or `ssh` (the program is copied to a Linux board and run there). |
| `chip` | The id `board.flash` takes for this method. |
| `baud` | The upload baud. |
| `protocol` | The tool's own protocol name: avrdude's `arduino`, `wiring`, `avr109`, `jtag2updi`. |
| `entry` | How the board enters its loader: `auto_reset` (the bridge pulls reset), `touch_1200` (opening the port at 1200 baud), `double_tap` (reset pressed twice), `boot_button`, `bootsel`, `power_on` (plugged in while the loader waits, as micronucleus does), `manual` or `none`. |
| `rescan` | `true` when the port goes away after the entry and comes back under another name, so the flasher looks for it again. |
| `volume` | The UF2 or mass storage drive's name: `RPI-RP2`, `NODE_F401RE`. |
| `family_id` | The UF2 family id, lower case hex: `0xe48bff56`. |
| `address` | Where the image goes, lower case hex: `0x1000`. |
| `tool` | The program that does it, where it is not obvious: `dfu-util`, `teensy_loader_cli`. |
| `note` | One line, such as the Nano's old bootloader at 57600 baud. |

Each USB id is `{id, port, mode, what, note}`: `id` is `vid:pid` in lower case hex, `port` is `native` (the chip's own USB), `bridge` (a USB serial chip) or `debugger` (an on-board probe), and `mode` is `app` (the default, while a program runs), `bootloader` (only while the loader runs) or `both` (the same id in both, so a flasher tells them apart by the interface class or by probing, and `note` says how).

### `debug`

`swd: {swdio, swclk}` and `jtag: {tck, tdo, tdi, tms}` as GPIOs, or a `connector` naming a header that is no GPIO, each optionally with `probe` naming the usual probe (`built-in USB Serial/JTAG`, `debugprobe`, `ST-Link`). A board with neither omits the block.

### `simulate`

```yaml
simulate:
  paths: [{path: chip, model: atmega328p, fidelity: cycle}, {path: interp, fidelity: source}]
```

`path` is `chip` (the compiled program on a chip model, which `model` names) or `interp` (the sketch source on the interpreter). `fidelity` is `cycle`, `instruction` or `source`. `status` is `ready` (the default) or `planned`, for the path the board takes once its chip model or its interpreter facts exist: the AVR boards plan the AVR cycle model (`atmega328p`, `atmega2560`, `atmega32u4`, `attiny85`, `attiny84`), and every other board the interpreter. The first ready path is the board's default. A board with no ready path gives `why`.

### `interp`

The C type widths come from the board's toolchain, which its `mcu.arch` names, so a file does not repeat them. A width a file gives must match, and the loader refuses one that does not:

| Toolchain | Archs | int | long | double | pointer | plain char |
| --- | --- | --- | --- | --- | --- | --- |
| avr-gcc 7.3, as the Arduino AVR and megaAVR cores ship it | `avr` | 16 bits | 32 bits | 32 bits | 2 bytes | signed |
| arm-none-eabi-gcc, the Xtensa ESP toolchains, riscv32 (ESP, RP2350, CH32V003) | `arm`, `xtensa`, `riscv` | 32 bits | 32 bits | 64 bits | 4 bytes | unsigned |

Sources: GCC's target headers (`gcc/config/avr/avr.h` sets a 16-bit int and pointer and `DEFAULT_SIGNED_CHAR 1`, and `gcc/config.gcc` makes 32 bits the AVR double when the build names no other; `gcc/config/xtensa/xtensa.h` and `gcc/config/riscv/riscv.h` set `DEFAULT_SIGNED_CHAR 0`); the Arm AAPCS32 (a plain `char` is an unsigned byte); the RISC-V psABI (`char` is unsigned, and int, long and pointers are 4 bytes on ILP32). The compilers the cores install agree: `avr-gcc -dM -E` gives `__SIZEOF_INT__ 2`, `__SIZEOF_LONG__ 4`, `__SIZEOF_DOUBLE__ 4`, `__SIZEOF_POINTER__ 2` and no `__CHAR_UNSIGNED__`, and the Arm, Xtensa (ESP32, S3, ESP8266) and RISC-V ESP compilers give 4, 4, 8, 4 and `__CHAR_UNSIGNED__`. A Linux board takes its widths from the system image it runs, so it gives none and lists `interp` as unverified.

The facts that change how a sketch runs on the interpreter: `name`, `int_bits`, `long_bits`, `double_bits`, `pointer_bytes`, `char_signed`, `chip_model` (what `ESP.getChipModel()` gives), `defines`, `pin_names`, `pin_modes`, `interrupt_modes`, `interrupt_pins` (AVR interrupt numbers to their pins), `eeprom_bytes` (the core's EEPROM, emulated or not), `adc_bits` (the default `analogRead` resolution, which can differ from the converter's), `max_ops_per_ms` (the instruction cap per simulated millisecond), `serial_defaults` (`false` when the core gives no default UART pins, as the AVR cores do), `serial_ports` (the hardware serial objects the core defines, 0 for `Serial`, 1 for `Serial1`, 2 for `Serial2`: the ESP32 core's `SOC_UART_NUM`, which counts the ESP8266's transmit-only UART1 too), `touch_bits` (the width of `touch_value_t`: 16 on the ESP32's first touch sensor, 32 on the S2's and S3's), `adc_widths` (the resolutions `analogSetWidth` takes, left out where the core has none: only the classic ESP32 core has it) and `deep_sleep_wakeups` (what wakes the chip from deep sleep through the core's calls: `timer`, `ext0`, `ext1`, `touch`, `gpio`, `ulp`). A board with an interpreter path ready gives them all, apart from `adc_widths` and `deep_sleep_wakeups`, which are empty when left out, and `touch_bits`, which only a touch board needs. A board with only a planned path may give any of them, and takes its widths from its toolchain.

### `firmware`

```yaml
firmware: {supported: true, profile: esp32s3, fqbn: "esp32:esp32:esp32s3:CDCOnBoot=cdc,PSRAM=opi,FlashSize=16M,FlashMode=qio,PartitionScheme=app3M_fat9M_16MB"}
firmware: {supported: false, why: The firmware's build stops on the C3, which it has no pin profile for yet.}
```

`profile` is the firmware's `BoardProfile` name, and the generated pin table is built from the board whose id is that profile. `fqbn` is the full build target of a firmware build when it differs from `toolchains.arduino.fqbn`. `builds` lists the targets of a board built more than one way, each `{fqbn, note}`, such as a Nano's two bootloaders, in place of `fqbn`. `check.sh` builds every one and fails one that passes its board's size limits. `macro` is the macro the board's core defines (`ARDUINO_AVR_NANO`). `leave_out` lists the firmware features a build leaves out to fit its board, each `{feature, why}`, with `feature` one of `nfc_rc522`. The generated header defines that feature's macro to 0 under the board's `macro`, the firmware README lists each with its reason, and a build that leaves something out keeps every safety check. `image` names the prebuilt image the app ships (`esp32.bin`), and `image_name` what the firmware sheet calls it.

### `release` and `suggest`

`release: {samples: true, lessons: true}` puts the board in the sample and lesson builds. `samples_name` is what the samples list calls it. `suggest: {digital, analog, servo}` lists, best first, the GPIOs the add-pin flow offers for each kind of part. Pins the board keeps for itself are never offered whatever the list says.

## The firmware pin table

`omni_boards.g.h` holds one capability byte per GPIO for each firmware profile, in the bits of `omni::Cap`, and each profile's SPI and I2C pins. A pin gets:

- nothing when it is `reserved`, `flash`, `radio`, `usb` or `serial`, or not in `pins`;
- `in` when it is `digital` or `input_only`, and `out` when it is `digital`;
- `pullup`, `pwm`, `servo` and `strap` from `pullup`, `pwm`, `servo` and `strapping`;
- `adc` when it is `analog` on a unit that reads with Wi-Fi on, since the firmware keeps Wi-Fi up.

## Converting a research note

The research notes in the board research template map onto this format section by section:

| Note section | Keys |
| --- | --- |
| Identity | `id`, `name`, `vendor`, `mcu`, `module`, `memory`, `power`, `capabilities`, `adc`, `interp.int_bits`, `interp.char_signed`, `interp.double_bits` |
| Toolchains | `toolchains.arduino`, `toolchains.platformio`, `toolchains.micropython`, `toolchains.circuitpython`, `toolchains.sdk` |
| Upload and flashing | `flash.methods`, `flash.bootloader`, `flash.usb` |
| Debug | `debug` |
| Pins | `physical.rows` from the header order, `pins` from the capability and alt function columns, `buses` from the default buses, `leds` and `buttons` from the onboard parts, reserved pins not on the header as `pins` entries with `reserved`, `flash` or `radio` |
| Radios and peripherals | `radios`, `capabilities` |
| Physical | `physical.size_mm`, `physical.pitch_mm`, `physical.row_spacing_in`, `physical.breadboard`, `physical.usb` |
| Gotchas | `notes` |
| Sources | `source` (the vendor page), `sources` (the rest) |
| Unverified fields | `unverified`, as dotted keys |

A board with no ready simulator path gives `simulate: {paths: [{..., status: planned}], why: ...}`, and a board the firmware has no profile for gives `firmware: {supported: false, why: ...}`, so a researched board joins the catalogue before any runtime supports it.
