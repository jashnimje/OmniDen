---
id: esp32-01
track: esp32
number: 1
title: The ESP32 board and its pins
plan: 20
board: esp32
goal: Blink an LED on a safe ESP32 pin, and say which pins carry 3.3 V logic, which are read at boot, which belong to the flash chip and which can only read.
parts:
  - {name: Red LED, kind: led}
  - {name: 220 Ohm resistor, kind: resistor}
safety: >-
  Every ESP32 pin works at 3.3 V and takes 3.6 V at most. Never wire a 5 V
  signal straight to one, such as a 5 V sensor's output or an Uno's pin:
  bring it down with a divider or a level shifter first. Never wire
  anything to GPIO 6 to 11, which belong to the flash chip.
datasheet: ESP32 datasheet, the pin list in "Pin Definitions" (the strapping pins table) and "Absolute Maximum Ratings".
check:
  kind: pin
  run_ms: 2600
  expect:
    - {pin: IO23, at_ms: 250, level: high}
    - {pin: IO23, at_ms: 750, level: low}
    - {pin: IO23, from_ms: 200, to_ms: 2600, edges: {min: 2, max: 2}}
  prompt: The LED on IO23 blinks, half a second on and half a second off, and the serial monitor at 115200 baud shows the chip and why it started.
quiz:
  - question: A 5 V sensor's output goes HIGH. What should sit between it and an ESP32 pin?
    choices:
      - Nothing, the pin is rated for it
      - A divider or a level shifter that brings it to about 3.3 V
      - A 220 Ohm resistor in series
    answer: 1
    why: An ESP32 pin takes 3.6 V at most. A 1 kOhm and 2 kOhm divider gives 5 x 2 / 3 = 3.33 V, and a series resistor alone still lets 5 V reach the pin.
  - question: Which pins must you never wire anything to on an ESP32 DevKitC?
    choices: [GPIO 34 to 39, GPIO 6 to 11, GPIO 21 and 22]
    answer: 1
    why: GPIO 6 to 11 run the flash chip the program lives in. Anything on them stops the board. 34 to 39 are fine as inputs, and 21 and 22 are the I2C pins.
  - question: Why is GPIO 12 a poor choice for a button with a pull-up?
    choices:
      - It cannot read a button
      - It is read at power-on to pick the flash voltage, and a high there stops the board starting
      - It is input only
    answer: 1
    why: GPIO 12 is a strapping pin. Held high at reset it picks 1.8 V for the flash, and the 3.3 V flash on the DevKitC will not start.
---

## Learn

The ESP32 is a different kind of board from the Uno. It has two processor cores at 240 MHz where the Uno has one at 16 MHz, 520 KB of RAM where the Uno has 2 KB, and Wi-Fi and Bluetooth built in. The program lives in a 4 MB flash chip beside it. The board in this track is the DevKitC: the ESP32 module, a USB socket with a USB-to-serial chip, a 3.3 V regulator and two buttons.

The big change for the pins is the voltage. The ESP32 runs at **3.3 V**, so a pin set HIGH gives 3.3 V, not 5 V, and a pin reads HIGH above about 2.5 V (0.75 x 3.3 V). Its pins take 3.6 V at most. 5 V on a pin, from a 5 V sensor or an Uno, can damage it in one go.

### Scene: level-shift (mode: direct)

Switch from direct to divider and to shifter. Straight in, the pin gets the full 5 V. A 1 kOhm and 2 kOhm divider brings it to 5 x 2 / 3 = 3.33 V, still read as HIGH. A divider suits a signal that only goes into the ESP32, and a level shifter chip one that goes both ways, as Foundations lesson 6 showed.

Not every pin is free to use:

- **Flash pins, GPIO 6 to 11.** They run the flash chip the program lives in. Using one stops the board. The DevKitC brings them out on its header anyway, labelled CLK, D0 to D3 and CMD.
- **Strapping pins, GPIO 0, 2, 5, 12 and 15.** The chip reads them for an instant at power-on to decide how to start. GPIO 0 held low starts the chip waiting for a new program (the BOOT button does exactly that), and GPIO 12 held high picks the wrong voltage for the flash. Something wired to one of these can stop the board starting. They work as outputs after start-up, but leave them free while you can.
- **Input-only pins, GPIO 34 to 39.** They can read, but cannot drive anything, and they have no pull-up or pull-down inside.
- **The serial pins, GPIO 1 and 3.** TX and RX carry the USB serial link, as pins 0 and 1 do on the Uno.

### Scene: pinout

IO23, the pin this lesson uses, is lit. The pins marked flash and boot are the ones to leave alone. That leaves plenty of free pins: 4, 13, 14, 16 to 19, 21 to 23, 25 to 27, 32 and 33.

The two buttons do jobs you do not get on the Uno. **EN** is reset. **BOOT** is GPIO 0: hold it while pressing EN and the chip waits for a new program. During an upload the USB chip on the DevKitC presses both for you, so you only need them when an upload will not start.

### Good practice

- Every pin works at 3.3 V. Put a divider or a level shifter between any 5 V signal and the ESP32, every time.
- Never wire anything to GPIO 6 to 11.
- Leave the strapping pins 0, 2, 5, 12 and 15 free. Use them last, and never for a button or a part that holds them at a level when the board starts.
- Use GPIO 34 to 39 only as inputs, each with a pull-up or pull-down resistor of its own.
- Print why the board started, at the top of every sketch. A board that restarts by itself prints a reason, such as a crash, a watchdog or a brown-out, and that reason is the first clue.

### The deeper idea

Every start-up has a reason, and `esp_reset_reason()` gives it: power on (which pressing EN also gives), a restart from the sketch, waking from deep sleep, a crash, a **watchdog** or a **brown-out**. A watchdog is a timer that restarts the chip when the program stops coming round, as lesson 10 shows. A brown-out is the supply dipping too low for the chip to run safely: the chip restarts itself rather than run wrong. The usual cause is the Wi-Fi radio drawing a burst of current from a weak USB cable or supply, which lesson 6 deals with.

The pin's output resistance matters more at 3.3 V. The ESP32's pin has about 33 Ohm inside it, so the LED here takes (3.3 V - 1.8 V) / (220 + 33 Ohm) = 5.9 mA, less than half what the same resistor gave on the Uno.

### Scene: led-resistor (ohms: 220, board: esp32)

The drawing uses the simulator's LED, which drops 1.86 V, so it shows 5.7 mA. Slide the resistor down to 100 Ohm for a brighter LED: (3.3 V - 1.8 V) / (100 + 33 Ohm) = 11 mA on paper and 10.5 mA in the drawing, still inside the pin's 20 mA rating.

## Wire

- IO23 -> 220 Ohm resistor -> LED long leg (the anode).
- LED short leg (the cathode) -> GND.

The DevKitC is wide: on most breadboards it covers all five holes on one side, so let one row of its pins hang over the edge, or use two breadboards side by side. IO23 is on the right-hand header, near the top. It is not a strapping pin, not a flash pin and not input only, so it is safe for an output.

The LED takes about 5.7 mA in the simulator and about 6 mA on a real board, well inside the pin's 20 mA.

## Code

```cpp
Serial.begin(115200);
```

The ESP32's sketches use 115200 baud, twelve times faster than the Uno lessons. Set the serial monitor to match.

```cpp
Serial.printf("Chip: %s, %d cores, %lu MHz\n", ESP.getChipModel(),
              ESP.getChipCores(), (unsigned long)ESP.getCpuFreqMHz());
```

`Serial.printf` prints text with values filled in: `%s` takes text, `%d` a whole number and `%lu` an unsigned long. The `ESP` object answers questions about the chip itself.

```cpp
const char *resetWords(esp_reset_reason_t reason) {
  switch (reason) {
    case ESP_RST_POWERON:
      return "power on";
```

`esp_reset_reason()` says why the chip started, and `resetWords()` turns the code into words. Every sketch in this track prints it first.

```cpp
digitalWrite(LED_PIN, HIGH);
delay(BLINK_MS);
```

The blink is the Uno's, unchanged: `pinMode`, `digitalWrite` and `delay` work the same on the ESP32.

## Simulate

Run it. The LED on IO23 blinks, and the serial monitor shows the chip, its cores and speed, the flash size, and `Started by: power on`. Then try what the simulator warns about: change `LED_PIN` to 34 and run it again, and it flags IO34 as input only. Change it to 12 and it warns that IO12 is a boot pin.

### Scene: timing (pins: IO23, from_ms: 0, to_ms: 2600)

This is the check's run of IO23: high for half a second, low for half a second, over and over. The check reads it high at 0.25 s, low at 0.75 s, and counts two more rising edges from 0.2 s to 2.6 s. The simulator runs your code, not the real chip, so its timing is approximate.

## Build

Install the ESP32 boards package in the board manager, pick ESP32 Dev Module as the board, and plug the DevKitC in with a USB cable that carries data, not only power. Wire the LED, flash the lesson and open the serial monitor at 115200 baud.

- If the upload stops at "Connecting...", hold BOOT, press and let go of EN, then let go of BOOT, and upload again.
- If the serial monitor shows nonsense, it is at the wrong speed: set it to 115200.
- If the board keeps restarting and prints `brownout`, the USB port or cable cannot give enough current. Try a shorter cable or a powered hub.

## Try it

Two pins with rules of their own. The first reads a 5 V sensor safely and the second reads a button on an input-only pin. Each has its own circuit.

## Done

You blinked an LED at 3.3 V, and learned which pins to leave alone: the flash pins always, the strapping pins at start-up, and the input-only pins for outputs. You print why the board started, the first clue when it restarts by itself. Next, the ESP32's PWM, which picks its own frequency and resolution.
