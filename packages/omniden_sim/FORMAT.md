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
| `network` | no | The simulated Wi-Fi, MQTT broker and web servers a board on the interpreter sees (see Network). |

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

Pins the simulator does not model (`RESET`, `AREF`, `EN`, `RUN`) are accepted with a warning and do nothing. The one exception is an ESP8266's `RST` joined to `D0` (GPIO 16): its deep sleep timer can only wake it through that wire, so without it the board sleeps for good.

### How each board runs

The Uno and the Nano run the compiled program on a model of their chip. Every other board runs the sketch's source on the interpreter, with each call to the board answered by the simulator: pins, buses, serial, time and the network. The runner says which in `Simulation.simulatorNote`, for the app to show: "Runs your code, not the real chip. Timing and Wi-Fi are simulated."

| Board | Pins | Analog in | Also |
| --- | --- | --- | --- |
| `esp32` | 3.3 V, 33 Ohm behind each output, 20 mA rated and 40 mA at most | 12 bits. 0.1 V reads 0, and full scale is 1.1, 1.5, 2.2 and 3.1 V at 0, 2.5, 6 and 11 dB (the default). GPIO 0, 2, 4, 12 to 15 and 25 to 27 are on ADC2, which reads nothing while Wi-Fi is on | DAC on GPIO 25 and 26 (8 bits); touch on T0 to T9 (GPIO 4, 0, 2, 15, 13, 12, 14, 27, 33, 32), lower when touched; GPIO 34 to 39 input only; 6 to 11 the flash; 0, 2, 5, 12 and 15 strapping |
| `esp32s3` | as the ESP32 | 12 bits, 0 V reads 0, full scale 0.95, 1.25, 1.75 and 3.1 V | touch on GPIO 1 to 14, higher when touched; 19 and 20 USB; 35 to 37 the flash |
| `esp32c3` | as the ESP32 | 12 bits, full scale 0.75, 1.05, 1.3 and 2.5 V | no DAC or touch; 2, 8 and 9 strapping |
| `esp8266`, `d1_mini` | 3.3 V, 40 Ohm, 12 mA rated | `A0` only, 10 bits, 0 to 3.2 V through the board's divider | deep sleep wakes only with `D0` wired to `RST` |
| `pico_w`, `pico2_w` | 3.3 V, 50 Ohm, 12 mA rated | GPIO 26 to 28, 12 bits, 0 to 3.3 V | |

LEDC PWM on the ESP32 family drives the pin at the frequency and resolution the sketch sets. `analogReadMilliVolts` gives the voltage itself inside the attenuation's range. A sketch that uses a pin the board lacks, drives an input-only pin, or touches a flash pin is flagged while it runs. Deep sleep releases every pin and starts the sketch again from `setup()` when its timer, wake pin or touch pad fires, with `RTC_DATA_ATTR` variables kept and `esp_sleep_get_wakeup_cause()` saying why. Preferences, and the EEPROM emulation, keep what they hold across a reset and a deep sleep.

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

### capacitor

A capacitor, such as the 100 nF that sits beside a chip's power pins. Pins `a` (`+`, `1`), `b` (`-`, `2`). The simulator solves steady DC, where a charged capacitor passes no current, so it joins nothing: it is there so the drawing and the build carry it.

- `farads`: 100 nF by default.

State: `farads`, `volts`.

### motor

A small DC motor. Pins `a` (`+`, `1`), `b` (`-`, `2`).

- `ohms`: winding resistance, 10 by default. The stall current is the supply over this.
- `rated_volts`: 5 by default. `rpm`: no-load speed at the rated voltage.

State: `volts`, `current_ma`, `speed` (-1 to 1), `rpm`.

### relay

A bare relay. Pins `coil1` (`coil+`), `coil2` (`coil-`), `com`, `no`, `nc`.

- `coil_ohms`: 70 by default. `coil_volts`: 5 by default. The contact pulls in at 75 % of the rated coil current and drops out below 25 %.

State: `energized`, `coil_ma`.

### pir

An HC-SR501 PIR motion sensor. Pins `vcc` (`+`, `vin`), `out` (`signal`, `sig`), `gnd` (`-`). Needs 4.5 to 20 V. The output goes high at 3.3 V, from the module's own regulator, so it suits a 3.3 V board too.

- `trigger`: `repeat` (default) is the jumper on H: each movement starts the time again, so the output stays high while someone keeps moving. `single` is L: the output falls after the time whatever happens.
- `delay_s`: the time pot, how long the output stays high after the last movement. 3 by default, 0.5 to 300.
- `block_s`: after the output falls the sensor ignores movement this long, 2.5 by default.
- `warmup_s`: for this long after power-on it holds the output low while it learns the room, 60 by default.

Control: `motion` (toggle: someone moving in view). State: `motion`, `out`, `warming`, `warm_left_s`, `blocked`, `powered`.

### npn_transistor

An NPN transistor such as the PN2222A or the 2N2222, in a TO-92 case. Pins in the case's order with the flat face forward: `emitter` (`e`), `base` (`b`), `collector` (`c`). The base-emitter junction is a diode; above it the collector takes `beta` times the base current, or as much as the load lets through when that is less, with `vce_sat` left across it (saturated).

- `beta`: the current gain, 200 by default.
- `vbe`: the base-emitter drop, 0.65 V by default.
- `vce_sat`: the collector-emitter voltage when saturated, 0.2 V by default.
- `max_ma`: the rated collector current, 600 by default. Above it the transistor is flagged.

State: `mode` (`cutoff`, `active` or `saturated`), `ib_ma`, `ic_ma`, `vce`, `vbe`.

### relay_module

A one-channel 5 V relay module: the relay with its transistor, flyback diode and optocoupler on the board, so the pin carries only the optocoupler's few milliamps and no coil check applies. Pins `vcc` (`+`, `dc+`), `gnd` (`-`, `dc-`), `in` (`in1`, `signal`, `s`), `com`, `no`, `nc`. Needs 4 to 5.5 V; on 3.3 V the coil never pulls in.

- `trigger`: `low` (default) switches on while IN is low, as most modules do; `high` while it is high.
- `coil_ohms`: 70 by default. `coil_volts`: 5 by default.

The contact moves 10 ms after the coil gets its current and 5 ms after it loses it. State: `energized`, `led` (the module's own LED), `coil_ma`, `in_ma`.

### hc05

An HC-05 Bluetooth serial module on its usual breakout board, with a simulated phone at the other end. Pins `state`, `rxd` (`rx`), `txd` (`tx`), `gnd`, `vcc` (`+5v`), `en` (`key`). Needs 3.6 to 6 V. TXD, RXD and STATE are 3.3 V logic: more than 3.6 V on RXD is a danger, so a 5 V board feeds it through a divider.

- `mode`: `data` (default) passes bytes between its pins and the phone at `baud`. `at` is as if its button was held at power-on (EN wired high does the same): it answers AT commands at 38400 baud, each line ending in CR LF: `AT`, `AT+NAME?`, `AT+NAME=`, `AT+UART?`, `AT+UART=`, `AT+PSWD?`, `AT+VERSION?`, `AT+ROLE?`, `AT+ROLE=`, `AT+ADDR?` and `AT+RESET`, with `OK` or `ERROR:(0)`.
- `baud`: the data-mode speed, 9600 by default.
- `name`: `HC-05` by default. `pin`: `1234` by default.

Controls: `connected` (toggle: the phone connects), `send` (text: the phone sends it, and a phone that sends is connected first). State: `connected`, `mode`, `baud`, `name`, `received` (what the phone got), `sent`, `powered`. STATE is high while the phone is connected.

### shift_register_74hc595

A 74HC595 8-bit shift register with output latches. Pins in its DIP order, 1 to 16: `q1` to `q7` (`qb` to `qh`), `gnd`, `q7s` (`q7'`, `qh'`), `srclr` (`mr`), `srclk` (`shcp`), `rclk` (`stcp`, `latch`), `oe`, `ser` (`ds`, `data`), `q0` (`qa`), `vcc`. Needs 2 to 6 V.

Each rising edge on SRCLK shifts SER in, a rising edge on RCLK copies the eight bits to Q0 to Q7, OE high lets the outputs float, and SRCLR low clears the shift stages. With SER on the board's MOSI pin and SRCLK on its SCK pin it takes whole bytes from `SPI.transfer`, most significant bit first. The outputs drive from VCC behind 50 Ohm. More than 35 mA on one output, or 70 mA through VCC or GND, is a danger; OE or SRCLR left unwired is a warning.

State: `shift`, `latch`, `pattern` (Q7 first, as `10100101`), `outputs` (Q0 first), `enabled`, `on_spi`, `powered`.

### ds18b20

A DS18B20 one-wire temperature sensor in a TO-92 case. Pins in the case's order, flat face forward: `gnd` (`-`), `dq` (`data`, `out`), `vcc` (`vdd`, `+`). Needs 3 to 5.5 V, or VDD tied to GND for parasite power from the data line. A bare sensor needs a 4.7 kOhm pull-up from DQ to VDD. Sensors on one wire share it, each with its own 64-bit address (family 0x28 and a CRC).

- `temperature`: -55 to 125 C, default 21.5.
- `resolution`: 9 to 12 bits, 12 by default. A conversion takes 93.75 ms at 9 bits and 750 ms at 12.
- `pullup`: `true` for a module board with its own 4.7 kOhm pull-up. `false` by default.

It answers READ ROM, MATCH ROM, SKIP ROM, SEARCH ROM and ALARM SEARCH, then CONVERT T, READ and WRITE SCRATCHPAD, COPY SCRATCHPAD, RECALL and READ POWER SUPPLY. Until its first conversion it reads 85 C, as the real sensor does. Control: `temperature`. State: `temperature`, `reading`, `resolution`, `conversions`, `address`, `powered`.

### bme280

A BME280 temperature, humidity and pressure sensor on a breakout board with its own regulator and 10 kOhm pull-ups to 3.3 V. Pins `vcc` (`vin`), `gnd`, `scl` (`sck`), `sda` (`sdi`). Needs 3 to 5.5 V. SDA and SCL go to the board's I2C pins.

- `address`: 0x76 (default) or 0x77.
- `temperature`: -40 to 85 C, default 21.5. `humidity`: 0 to 100 %, default 45. `pressure`: 30000 to 110000 Pa, default 101325.

It has the real register map, calibration included, and its raw readings are the ones the datasheet's compensation turns into the set values. Controls: `temperature`, `humidity`, `pressure`. State: `temperature`, `humidity`, `pressure`, `mode` (`sleep`, `forced` or `normal`), `measurements`, `powered`.

### ssd1306

A 0.96 inch OLED display with an SSD1306 controller on I2C. Pins `gnd`, `vcc` (`vdd`), `scl` (`sck`), `sda`. Needs 3 to 5.5 V. SDA and SCL go to the board's I2C pins.

- `address`: 0x3C (default) or 0x3D.
- `height`: 64 (default) for a 128x64 panel, 32 for a 128x32 one.

It decodes the controller's commands and data, and the panel shows its display RAM. State: `panel` (the pixels as seen, one byte per 8 rows of a column, a page at a time), `ram` (the controller's 1024 bytes), `width`, `height`, `on`, `inverted`, `contrast`, `flip_x`, `flip_y`, `powered`.

### led_strip

A strip of WS2812 addressable LEDs. Pins `vcc` (`vin`, `5v`, `+`), `din` (`data`), `gnd` (`-`). Needs 3.5 to 5.5 V. Each LED draws up to 60 mA at full white from VCC. A strip on 5 V fed 3.3 V data is a warning: it reads a high only above 3.5 V.

- `count`: how many LEDs, 1 to 300, 8 by default.

State: `colors` (one `#rrggbb` per LED), `count`, `frames`, `current_ma`, `powered`.

### touch_pad

A touch pad on one of the board's touch pins: a bare copper pad or a wire end. Pin `pad` (`a`, `touch`).

- `strength`: how firmly a finger presses, 0 to 1, default 1.

Controls: `touched` (toggle), `strength` (range). State: `touched`, `strength`, `touch` (the strength while touched, else 0).

### ir_led

An infrared LED, 940 nm. Pins `anode` (`+`, `a`, `long`) and `cathode` (`-`, `k`, `c`, `short`). It lights while more than 1 mA flows, and its light reaches every `ir_receiver` in the circuit. A pin cannot drive one hard enough for a useful range, so the samples switch it through an `npn_transistor` from 5 V.

- `vf`: forward voltage, 1.2 V by default. `max_ma`: 100 by default.

State: `lit`, `current_ma`, `flashes` (how many times it has lit, which counts the carrier's cycles).

### ir_receiver

An IR receiver module (TSOP38238, VS1838B). Pins `out` (`data`, `dat`, `s`, `signal`), `gnd` (`-`), `vcc` (`+`, `vs`). Needs 2.5 to 5.5 V. OUT has a 30 kOhm pull-up to VCC and goes low while light flashing at the carrier arrives from an `ir_led` or an `ir_remote`, 100 us after the light starts and 100 us after it stops, so each burst keeps its length. It decodes what it hears, NEC, RC5 and Sony, so the drawing shows the last code. State: `out`, `receiving`, `last_code` (such as `NEC address 0x0 command 0x45`), `codes`, `powered`.

### ir_remote

A handheld IR remote with the 21 keys of the common mini remote. It has no pins: its keys send to every `ir_receiver` in the circuit.

- `protocol`: `nec` (default), `rc5` or `sony` (12 bits).
- `address`: the device address its codes carry, 0 by default.

Controls: one momentary control per key, `ch_minus`, `ch`, `ch_plus`, `prev`, `next`, `play`, `vol_minus`, `vol_plus`, `eq`, `0` to `9`, `100_plus` and `200_plus`, each sending its NEC command (`ch_minus` is 0x45, `vol_plus` 0x15, `1` 0x0C). Holding a key sends the repeats a real remote does: NEC's short repeat frame every 110 ms, a whole RC5 frame every 114 ms or Sony frame every 45 ms. `send` (text) sends one command in hex, such as `0x45`. State: `held`, `protocol`, `address`, `sent`.

### rf433_transmitter

A 433 MHz on-off keyed transmitter (FS1000A). Pins `data` (`atad`, `din`, `in`), `vcc` (`+`), `gnd` (`-`). Needs 3 to 12 V. It sends the carrier while DATA is high, and every `rf433_receiver` and `rf433_socket` in the circuit hears it. State: `sending`, `bursts`.

### rf433_receiver

A 433 MHz receiver (RXB6, XY-MK-5V). Pins `vcc` (`+`), `data` (`dout`, `out`), `gnd` (`-`). Needs 3 to 5.5 V. DATA drives VCC while it hears a carrier and 0 V otherwise, 20 us behind the air. It decodes what it hears the way the RCSwitch library does, so the drawing shows the last code. State: `data`, `last_code`, `last_bits`, `last_protocol`.

### rf433_socket

A remote-controlled mains socket and its handset. It has no pins. It switches on when it hears `on_code` and off at `off_code` on 433 MHz, from its handset or from a board's transmitter.

- `on_code`: 5393 by default. `off_code`: 5396 by default. `bits`: 24 by default.
- `protocol`: the pulse timing, 1 to 12, numbered as RCSwitch numbers them (1 is 350 us pulses with a 1:31 sync).

Controls: `press_on` and `press_off` (momentary): the handset sends that code ten times. State: `on`, `switches`, `on_code`, `off_code`.

### rc522

An RC522 RFID reader: an MFRC522 on SPI. Pins `sda` (`ss`, `nss`, `cs`), `sck` (`clk`), `mosi`, `miso`, `irq`, `gnd`, `rst` (`nrstpd`, `reset`), `vcc` (`3.3v`, `3v3`). Needs 2.5 to 3.6 V. MOSI, MISO and SCK go to the board's SPI pins, and SDA is its select line. RST low holds it powered down, and its rise resets it.

It answers at register level as the chip does: the 64-byte FIFO, the command register (Idle, Mem, CalcCRC, Transceive, MFAuthent, SoftReset), the interrupt bits, the CRC coprocessor, the timer that ends a wait for a card (25 ms as the MFRC522 library sets it), the antenna bits and VersionReg (0x92, version 2.0), so the library compiled for the Uno and the interpreter's port of it both read cards. It reads the first `rfid_card` in the circuit that is `tapped`. State: `powered`, `antenna`, `card` (the UID of the card on it), `transceives`.

### rfid_card

A MIFARE Classic 1K card: 16 sectors of four 16-byte blocks, every sector's key A and key B FF FF FF FF FF FF from new. It has no pins.

- `uid`: its 4-byte ID in hex, `DE AD BE EF` by default. Block 0 holds it with its BCC, SAK 0x08 and ATQA 0x0004.

It answers REQA and WUPA, the cascade level 1 anticollision and select, HLTA, and, after a key A or key B authentication of a block's sector, READ, WRITE, INCREMENT, DECREMENT, RESTORE and TRANSFER, with the 4-bit ACK or NAK. Block 0 cannot be written, and a sector trailer reads back with key A as zeros. Crypto1, the cipher on the air, is left out: the MFRC522 deciphers in its own hardware, so no sketch sees it, while its MFCrypto1On bit and the effects of a wrong key are modelled. Control: `tapped` (toggle: the card is held on the reader; taking it off sends it back to idle). State: `tapped`, `uid`, `reads`, `writes`, `block1`.

### ld2410

An HLK-LD2410 24 GHz presence radar. Pins `vcc` (`5v`), `gnd`, `tx`, `rx`, `out` (`io`, `ot2`). Needs 4.5 to 5.5 V; TX, RX and OUT are 3.3 V logic. OUT is high while it senses someone, and stays high `hold_s` after they go.

- `baud`: its serial speed, 256000 by default.
- `distance`: where the person is, 0 to 600 cm, 150 by default.
- `hold_s`: the no-one duration, 5 s by default.

Ten times a second TX sends a data frame (the target state, the moving and the still target's distance and energy, the detection distance), or an engineering frame with each gate's energies once engineering mode is on. On RX it takes the configuration commands of its serial protocol: enter and leave configuration mode, read the firmware version (V1.02.22062416), read the configuration, set the maximum gates and the no-one duration, set a gate's sensitivity, start and end engineering mode, factory reset and restart, each answered with an acknowledgement frame. Controls: `person` (toggle: someone is in the room), `walking` (toggle: moving, else sitting still), `distance` (range). State: `person`, `walking`, `distance_cm`, `out`, `config_mode`, `engineering`, `frames`, `rx_errors`, `powered`.

### level_shifter

A 4-channel bidirectional logic level shifter, the BSS138 module. Pins `lv` (`3v3`), `hv` (`5v`), `gnd`, and `lv1` to `lv4` with `hv1` to `hv4`, one pair per channel. Each channel has a 10 kOhm pull-up to LV on its low side and to HV on its high side, and pulling either side low pulls the other low too, so a 3.3 V board's pin never sees the 5 V side. A part whose SDA and SCL reach the board's I2C pins through two channels is on the board's bus. State: `ch1` to `ch4` (`high` or `low`), `supplied`.

## Network

A board on the interpreter joins a simulated network. The circuit says what is on it:

```yaml
network:
  wifi:                          # the access points a scan finds
    - {ssid: Home, password: password1, rssi: -55}
    - {ssid: Cafe}               # open, no password
  saved: Home                    # the network the board already remembers
  mqtt: {host: broker.local, port: 1883, user: den, password: secret}
  http:                          # what web servers answer
    - {url: "http://weather.local/now", body: "21.5", content_type: text/plain}
    - {url: "http://api.local/log", method: POST, status: 201, body: ok}
  join_ms: 1500                  # how long joining takes
```

| Key | What it is |
| --- | --- |
| `wifi` | Each access point: `ssid`, `password` (8 characters or more, or none for an open network) and `rssi` (-100 to 0 dBm, -55 by default). |
| `saved` | One of the `wifi` names. `WiFi.begin()` with no name joins it, and so does the portal library's `autoConnect`. A network the board joins becomes the saved one, and stays saved across a reset. |
| `mqtt` | The broker: `host` (`broker.local` by default, also reached at 192.168.1.2), `port` (1883), and `user` and `password` when it wants them. |
| `http` | The answers of the web servers on the network: `url`, `method` (`GET`), `status` (200), `body` and `content_type` (`text/plain`). A request for anything else is refused. |
| `join_ms` | 0 to 60000, 1500 by default. |
| `ota` | A computer on the network sending the board a new sketch: `at_ms` (when, 5000 by default), `size` (bytes, 262144 by default) and `password` (the one it gives). The board's ArduinoOTA takes it a step each `handle()`: start, ten progress reports, end, then a restart. A password that is not the sketch's `setPassword` gets the error callback with `OTA_AUTH_ERROR` (0). |

What the board sees:

- **Joining** takes `join_ms`, then the status is connected (3), no such network (1) or a wrong password (4). DHCP gives the first board 192.168.1.100, with the gateway at 192.168.1.1.
- **Its own access point** (`WiFi.softAP`) is at 192.168.4.1. The simulated browser joins it when it fetches that address.
- **mDNS** (`MDNS.begin("garden")`) makes the board answer `garden.local`.
- **Its web server** gets requests from the simulated browser, by address, by mDNS name or on its access point. Each is answered when the sketch's `handleClient()` runs its route.
- **HTTPClient and WiFiClient** reach the `http` answers. TCP gets a full HTTP reply and then closes.
- **MQTT**: the board connects, publishes and subscribes, with `+` and `#` in topics and retained messages. A lesson or the app watches every message and publishes to the board.
- **Bluetooth LE** has a simulated phone: it sees the board's advert, connects, reads and writes characteristics and receives notifications.
- **Over-the-air updates** arrive from the `ota` key, or from `sendUpdate` on the network, and the network log shows each step.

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

- `seat`: the hole each pin is in, `{anode: f16, cathode: f17}`. The pins go in a straight line along a row or down a column. A two-pin part's legs reach any number of holes; the pins of a part with more sit one hole apart. A DIP chip (the 74HC595) has two rows of pins three holes apart, 0.3 inch: pins 1 to n/2 along one row and the rest back along the other, so it seats across the centre channel with one row in e and the other in f, either way round.
- `at`: where the part's first pin is, `{x: -10, y: 40}`, for a part off the breadboard. `rot` turns it 0, 90, 180 or 270 degrees clockwise about that pin, and `span` sets how many holes a two-pin part's legs reach when it is not the kind's own (4 for a resistor or diode, 2 for a button, buzzer or motor, 1 for the rest).

`flip: true` mirrors a part's pins along their row, so its two ends swap holes. `layout.board_at` is where the board's top left corner sits.

A part with neither `seat` nor `at` is placed as Layout hints place it.

### Wires

`wires` is a list of wires. Each has an `id`, two ends `from` and `to`, optional `bends` (a list of `[x, y]` grid points between the ends) and a `color`: `black`, `red`, `yellow`, `green`, `blue`, `orange`, `purple`, `white`, `brown` or `grey`. An end is a part pin (`led1.anode`), a board pin (`board.D9`) or a breadboard hole (`e12`).

### Layers

Each part and wire can carry four more keys, written only when set, and `layout.board_layer` and `layout.breadboard_layer` carry the first two for the board and the breadboard:

- `hidden: true`: drawn faint, so the rest stands out. It is still in the circuit and still simulated.
- `locked: true`: it cannot be moved, turned, flipped, seated or rewired until it is unlocked. Deleting it still works.
- `disabled: true`: turned off. It stays in the file and is drawn dashed, but it joins nothing: its pins and ends are in no net, a wire on one of its pins joins nothing either, and the simulator runs the circuit without it. The board and the breadboard are never turned off.
- `group: <name>`: the group it moves, hides, locks and turns off with, such as a sensor and its resistor.

A wire can also have a `label`, what the learner calls it.

```yaml
layout: {breadboard: half, board: left, board_layer: {locked: true}}
parts:
  - {id: r1, kind: resistor, seat: {a: e12, b: e16}, disabled: true, group: indicator}
  - {id: led1, kind: led, seat: {anode: f16, cathode: f17}, group: indicator}
wires:
  - {id: w2, from: d16, to: g16, color: green, hidden: true, label: to the LED}
```

### The nets come from the drawing

In a file with `wires`, seats or places, the nets are worked out and the file's own `nets` are not read for joining. Two pins are joined when a wire runs between them, when they sit in one strip, or through any chain of those:

- Each column of rows a to e is one strip, and so is each column of f to j. The channel between e and f joins nothing.
- Each rail is one strip down its length. On a full breadboard with `rails: split` (the default) each rail is split in the middle: columns 1 to 31 and 32 to 63 are two strips.
- A hole holds one lead. A pin or wire end pushed into a hole another lead already holds is not in it, and a pin that is in no hole and has no wire is open.

The workbench writes the worked-out `nets` too, with their names, so a reader that knows only nets runs the same circuit. When a file's `nets` join something other than its wires do, loading warns and the wires are used.

### Laid out from nets

A file with only nets and layout hints opens in the workbench laid out: the board beside the breadboard, each part seated where its `place` hint says when that keeps every strip to one net, or in the next free strips when it does not, and the parts in `offBoardKinds` (servo, LCD, motor, relay, relay module, LED strip) hung below on wires. Wires are then added, supply nets on the rails and the others as a chain from the board pin through each strip, until the drawing joins exactly what the nets join.

## diagram.json

The workbench reads and writes the diagram.json format online microcontroller simulators use (`diagram_json.dart`): a `parts` list, each with a `type`, an `id`, `left` and `top` in pixels, `rotate`, `hide` and `attrs`, and a `connections` list, each `[from, to, colour, route]` with ends written `id:pin`. The mapping of types, pins and attributes is one table, `diagram_json_types.dart`, which is the only place the format's own type ids appear.

### What maps

| Format type | Here | Pins | Attributes |
| --- | --- | --- | --- |
| Uno, Nano boards | `uno`, `nano` | `13`, `A0`, `GND.1`, `5V`, `3.3V`, `VIN` | none |
| Pico, Pico W | `pico_w` | `GP0` to `GP28`, `GND.n`, `VBUS`, `VSYS`, `3V3` | none |
| Pico 2, Pico 2 W | `pico2_w` | as the Pico | none |
| ESP32 DevKitC v4 | `esp32` | GPIO numbers, `TX`, `RX`, `5V`, `3V3`, `GND.n` | none |
| ESP32 DevKit v1 | `esp32` | `D2`, `D13` (GPIO numbers), `TX0`, `RX0`, `TX2`, `RX2`, `VIN` | none |
| ESP32-S3 DevKitC-1, ESP32-C3 DevKitM-1 | `esp32s3`, `esp32c3` | GPIO numbers, `5V`, `3V3.n`, `GND.n` | none |
| Half, full and mini breadboards | the breadboard | `12t.c`, `12b.h`, rails `tp`, `tn`, `bp`, `bn` with a hole number | none |
| resistor | `resistor` | `1`, `2` | `value` to `ohms` |
| LED | `led` | `A`, `C` | `color`, `label` |
| RGB LED | `rgb_led` | `R`, `G`, `B`, `COM` | `common` |
| pushbutton, 6 mm pushbutton | `button` | `1.l`, `1.r` to `a`, `2.l`, `2.r` to `b` | `label` |
| potentiometer, slide potentiometer | `knob` | `GND`, `SIG`, `VCC` | `value` 0 to 1023 to `position` 0 to 1 |
| photoresistor module | `light_sensor` and a 10 kOhm `resistor` | `AO`, `GND`, `VCC` | `lux`, `rl10` (kOhm) to `r10`, `gamma` |
| buzzer | `buzzer` | `2` to `pos`, `1` to `neg` | none |
| servo | `servo` | `PWM`, `V+`, `GND` | none |
| 16x2 LCD with `pins: i2c` | `lcd1602_i2c` | `GND`, `VCC`, `SDA`, `SCL` | `i2cAddress` to `address` |
| DHT22 | `dht22` | `VCC`, `SDA` to `data`, `GND` | `temperature`, `humidity` |
| HC-SR04 | `hcsr04` | `VCC`, `TRIG`, `ECHO`, `GND` | `distance` to `distance_cm` |
| PIR motion sensor | `pir` | `VCC`, `OUT`, `GND` | `delayTime`, `inhibitTime`, `retrigger` |
| relay module | `relay_module` | `VCC`, `GND`, `IN`, `COM`, `NO`, `NC` | `transistor` npn or pnp to `trigger` high or low |
| 74HC595 | `shift_register_74hc595` | `DS`, `SHCP`, `STCP`, `OE`, `MR`, `Q0` to `Q7`, `Q7S`, `GND`, `VCC` | none |
| DS18B20 | `ds18b20`, with its pull-up on | `VCC`, `DQ`, `GND` | `temperature` |
| SSD1306 (both types) | `ssd1306` | `GND`, `VCC` or `VIN`, `SCL` or `CLK`, `SDA` or `DATA` | `i2cAddress` |
| LED strip, NeoPixel, LED ring | `led_strip` | `VDD`, `DIN`, `VSS` (`VCC`, `GND` on the ring) | `pixels` to `count` |
| IR receiver | `ir_receiver` | `GND`, `VCC`, `DAT` to `out` | none |
| IR remote | `ir_remote` | none | none |

Where the format's default differs from ours, an import sets the property to the format's: a potentiometer starts at 0, an RGB LED's common pin is the anode, a relay module switches on high, and so on. Mega, ATtiny85, the other ESP32 chips and the STM32 boards have no board model here. The slide switch, 7-segment display, TM1637 display, keypad, rotary encoder, parallel 16x2 LCD and 20x4 LCD have no part model yet. Each is a row in the table with its pins listed, ready for its kind. The BME280, NPN transistor, HC-05, diode, motor, bare relay, touch pad, IR LED, the 433 MHz parts, the RC522, the RFID card and the LD2410 have no type in the format's reference, so an export leaves them out.

### Import

- **Positions:** pixels become grid steps of 9.6 pixels (96 to the inch). With a breadboard, the format draws it across and the workbench upright, so the two axes swap and each part keeps its side of it. A part that is not seated is moved right of the breadboard, so none of its pins lands in a hole by chance.
- **Seats:** a connection from a part pin to a breadboard hole with an empty colour or the `$bb` route step is a seat. A part whose every pin has one is seated in those holes. A DIP chip seated across the channel seats there. A part whose holes do not fit sits beside the breadboard with a wire from each pin to its hole. A pushbutton's second leg on each contact is a wire to its hole.
- **Holes:** a hole here holds one lead, so a second lead in a hole goes in the next free hole of the same strip, which joins the same. A full breadboard's rails are one strip end to end.
- **Wires:** each other connection is a wire. Its colour maps to ours (gold to yellow, violet and magenta to purple, gray to grey, cyan to blue), and an empty colour makes it hidden. Its route steps become bends: those before `*` from the first pin, those after it from the second pin in reverse, and a corner where they meet.
- **Unknown parts:** a type with no model becomes a placeholder part that keeps its JSON, shows "No model yet for TYPE", joins nothing, and is written back unchanged. A connection to one, to a pin with no match here, or to `$serialMonitor` is kept as it came and not drawn.
- **No board:** a diagram with no board, or one with no model, opens on an Uno, and the board part is kept for export.
- **Warnings:** the import lists each thing it could not carry over exactly, in plain words: an unknown part or board, a pin or attribute with no match, an approximate part, route or colour, a part that did not fit its holes, a moved hole, and a bad part or connection.

### Export

An export writes `version: 1`, the `author` and `editor` the file came with (`editor` is the format's own value for a new one), the parts, then the connections. A part or wire the learner has not changed since the import is written exactly as it came, with its attributes, pin names and route. A changed one is written anew: a moved part by the same steps from its own pixels, its mapped attributes from its properties, a wire's colour and its bends as `h` and `v` steps from its first pin. A seated part writes a `$bb` connection for each pin. The file's other top-level keys (`serialMonitor`, `dependencies` and any others) are written back as they came, in their order. Ids stay the same both ways.

The simulated network has no place in diagram.json, so it is left out, and the circuit file keeps it. A split rail cannot be said there, and a mini breadboard whose rails are used is written as a half breadboard. A bare light sensor is written as the photoresistor module, which adds its own resistor. Each of these is an export warning.

### Round trips

Exact: every part, wire, attribute and unknown key a learner has not changed, placeholders and kept connections included, so import, export, import gives the same parts, wires and nets. Approximate: positions next to a part a different shape here, routes, wire colours with no match here, rails split in the middle, the photoresistor module's DO output and the parts and boards with no model. Each shows as a warning when it happens.

## Checks on the file

`loadCircuit` returns every issue at once, each with where it is (`parts[2].props.ohms`) and a plain message. Errors stop the circuit from loading:

- the text is not JSON or YAML, or not a map
- a missing or unknown `format` or `board`
- a part with no id, an id that breaks the id rule or repeats, or an unknown kind
- a required property missing, or a value of the wrong type or out of range
- a pin written wrongly, naming a part that does not exist, or a pin the part or board does not have
- a hole that is not a hole, or past the breadboard's columns
- a seat whose holes do not fit the part, or a wire end that is not a pin or a hole on the bench
- a `network` with a Wi-Fi password under 8 characters, a `saved` name that is not one of its networks, a port, status or `join_ms` out of range, or a web answer with no url

Warnings load but are listed: unknown keys and properties, pins left unconnected, a pin in two nets, a net with one pin, board pins the simulator does not model, and nets that disagree with a workbench file's wires.

## Versions

The version changes only when an existing file would read differently. New part kinds, properties and optional keys are added within format 1.
