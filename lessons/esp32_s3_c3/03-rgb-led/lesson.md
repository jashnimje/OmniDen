---
id: esp32_s3_c3-03
track: esp32_s3_c3
number: 3
title: The RGB LED on the board
board: esp32s3
goal: Set the S3 board's own RGB LED to any colour with the NeoPixel library, and say how one data wire carries a colour for every LED on a strip.
parts:
  - {name: 8-LED WS2812 strip (exercise 3), kind: led_strip}
datasheet: WS2812B datasheet, the data transfer time table and the "Composition of 24bit data" figure (green first, then red, then blue).
check:
  kind: serial
  run_ms: 1800
  lines:
    - RGB LED on GPIO 38
    - "LED: red #280000"
    - "LED: green #002800"
    - "LED: blue #000028"
  prompt: >-
    Look at the small LED beside the module and open the serial monitor at
    115200 baud. It turns red, green and blue, half a second each, and the
    monitor prints each colour.
quiz:
  - question: How many wires carry the colours from the board to a strip of 8 WS2812 LEDs?
    choices: [One data wire, Three, one per colour, Eight, one per LED]
    answer: 0
    why: Each LED keeps the first 24 bits it hears and passes the rest along to the next one, so one data wire reaches every LED.
  - question: Red at 40 and green at 40, with blue at 0. What colour do you see?
    choices: [White, Yellow, Cyan]
    answer: 1
    why: Red and green light together mix to yellow in the eye. Cyan is green and blue, and white needs all three.
  - question: A strip of 8 shows full white. About how much current does it take from 5V?
    choices: [About 20 mA, About 160 mA, About 480 mA]
    answer: 2
    why: Each LED takes about 60 mA at full white, 20 mA for each colour, so 8 x 60 mA = 480 mA, close to all a USB port gives.
---

## Learn

The S3 DevKitC-1 has an LED that the ESP32 DevKitC lacks: a **WS2812**, a red, a green and a blue LED with a tiny controller chip, all in one package the size of a grain of rice. On the current v1.1 board it is wired to GPIO 38. The first v1.0 boards wired it to GPIO 48, so look at the label near the module before you start.

A WS2812 does not take a level or PWM on its pin. It takes a stream of bits on one **data** wire at 800,000 bits a second. Each LED needs 24 bits: 8 for green, 8 for red and 8 for blue, in that order, each from 0 (off) to 255 (full). The controller in the LED keeps the first 24 bits it hears and passes everything after them along its own output, so a strip of LEDs chained one after another needs one data wire for all of them. The strips in the parts track are made of the same LED.

The bits are too fast to send with `digitalWrite`, so a library does it: the **NeoPixel library**. You tell it how many LEDs there are and on which pin, set each LED's colour, then call `show()` to send them all. Mixing two or three colours makes the rest: red and green make yellow, green and blue cyan, red and blue magenta, and all three white.

The colours are written as **hex**, base sixteen, the way web pages write colours: `#280000` is red 0x28, green 0x00 and blue 0x00. 0x28 is 2 x 16 + 8 = 40.

### Good practice

- Keep the colour level low. Each colour of a WS2812 takes up to about 20 mA at 255, so 60 mA for full white. At 40 of 255 it takes about 20 x 40 / 255 = 3 mA, plenty to see on a desk.
- Work out a strip's current before you plug it in: 60 mA for each LED at full white. A strip of 8 can take 480 mA, about all a USB port gives, so a longer strip needs its own 5 V supply sharing a ground with the board.
- A strip runs on 5 V and the S3 sends its data at 3.3 V. The LED reads a high only above 0.7 x 5 V = 3.5 V, so 3.3 V is just under. Most strips read it, but a level shifter chip that reads 3.3 V and gives 5 V, such as a 74AHCT125, makes it certain.
- Use the LED's GPIO number as a named constant, and check which one your board has. The board package's own name for the LED, `RGB_BUILTIN`, is a stand-in that its `digitalWrite` shortcut understands, not a GPIO number the library can use.

### The deeper idea

Each bit is a pulse on the data wire, 1.25 microseconds long: a 1 is high for about 0.8 microseconds and a 0 for about 0.4. One LED's 24 bits therefore take 30 microseconds, and 8 LEDs take 240. When the wire stays low for more than 50 microseconds, every LED shows the colour it kept, all at once.

The library also has `setBrightness()`, which scales every colour as you set it. It throws away detail: red 255 at brightness 40 is stored as 39, and `getPixelColor()` hands back `#F90000`, not `#FF0000`. Scaling the colours yourself, as the sketch does with `LEVEL`, keeps the numbers you meant.

## Wire

Nothing to wire: the LED is on the board, beside the module, with its data wire on GPIO 38.

Exercise 3 adds a strip of 8:

- Strip 5V (or VCC) -> 5V.
- Strip DIN -> GPIO 5.
- Strip GND -> GND.

GPIO 5 is not a strapping pin, not a flash pin and not a USB pin, so it is free for an output. The strip's data has an arrow printed along it: wire DIN, the end the arrows point away from.

### Scene: pinout (pins: GPIO38 GPIO5)

GPIO 38, the board LED's data line, and GPIO 5, the strip's, are lit. Neither carries a mark, unlike the boot, PSRAM and USB pins.

## Code

```cpp
Adafruit_NeoPixel rgb(PIXELS, RGB_PIN, NEO_GRB + NEO_KHZ800);
```

One LED on GPIO 38. `NEO_GRB` says the LED takes green first, and `NEO_KHZ800` that it takes 800,000 bits a second.

```cpp
rgb.setPixelColor(0, rgb.Color(red, green, blue));
rgb.show();
```

`setPixelColor` stores a colour for LED 0, the first and here the only one. Nothing changes on the LED until `show()` sends the bits.

```cpp
Serial.printf("LED: %s #%06lX\n", name, (unsigned long)rgb.getPixelColor(0));
```

`getPixelColor` hands back what the library holds for the LED. `%06lX` prints it in hex, six digits with leading zeros.

## Simulate

### Scene: ws2812 (pin: GPIO38, frame: 1, led: 1)

The first frame of the lesson's run, from what the sketch sent on GPIO 38: red at 40 of 255. The LED takes green first, then red, then blue, highest bit first, so red 40 (0x28, 00101000) is the middle byte. Each bit is 1.25 us: a 1 high for 0.8 us and a 0 for 0.4 us. A low of 50 us after the last bit shows the colour.

Run it, and the serial monitor shows `RGB LED on GPIO 38`, then red, green and blue in turn, with their hex. The simulator runs your code, not the real chip: it does not draw the LED on the board, so the serial line is how you see what the sketch sent. In exercise 3 the strip is a part in the circuit, and it shows its colours.

The check reads the serial port for the pin and the first three colours, in order.

## Build

Install the ESP32 boards package if you have not, pick ESP32S3 Dev Module as the board, and install the NeoPixel library from the library manager. Plug the board in by the USB socket marked USB or COM, flash the lesson and open the serial monitor at 115200 baud.

- If the LED stays dark, your board may have it on GPIO 48. Change `RGB_PIN` and flash again.
- If the colours are swapped, such as green when you asked for red, the LED takes red first: change `NEO_GRB` to `NEO_RGB`.

## Try it

Three changes. The first two use the LED on the board, and the third adds a strip of eight, so it has a circuit of its own.

## Done

You set the board's own RGB LED to any colour over one data wire, with the NeoPixel library, and worked out how much current a strip of them takes. Next, the C3, the smallest of the family, and what its single RISC-V core and fewer pins mean for a sketch.
