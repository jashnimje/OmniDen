---
id: uno-13
track: uno
number: 13
title: Text on the 16x2 LCD
plan: 13
board: uno
goal: Find the LCD's I2C address with a scanner, then write two lines of text on it with the LiquidCrystal I2C library.
parts:
  - {name: 16x2 LCD with I2C backpack, kind: lcd1602_i2c}
datasheet: PCF8574 datasheet, the parts on the I2C address and the address byte; HD44780 datasheet, the instruction table.
check:
  kind: serial
  run_ms: 1500
  lines: [Scanning I2C..., I2C device at 0x27, "Line 1: Hello, Omni Den", "Line 2: Lesson 13"]
  prompt: Open the serial monitor at 9600 baud. It lists the LCD's address, and the LCD shows Hello, Omni Den above Lesson 13.
quiz:
  - question: The scanner prints "I2C device at 0x3F". What do you change in the sketch?
    choices:
      - The address in LiquidCrystal_I2C lcd(0x3F, 16, 2)
      - The pins, to A2 and A3
      - Nothing, the library finds it by itself
    answer: 0
    why: Each I2C device answers only to its own address. A backpack with the PCF8574A chip sits at 0x3F instead of 0x27, and the sketch has to ask for that one.
  - question: The backlight is on but there is no text, or only a row of solid blocks. What do you try first?
    choices:
      - Swap SDA and SCL
      - Turn the contrast pot on the back of the backpack
      - Change the address to 0x3F
    answer: 1
    why: The contrast sets how dark the dots are. Too far one way hides the text, too far the other shows every dot as a block. It is the most common cause of a blank screen that still glows.
  - question: lcd.setCursor(3, 1) puts the next character where?
    choices:
      - Column 4 of the second line
      - Column 2 of the first line
      - Line 3, column 1
    answer: 0
    why: setCursor takes the column first, then the row, both counted from 0. Column 3 is the fourth place, row 1 is the second line.
---

## Learn

A 16x2 LCD shows two lines of 16 characters each. Each character is drawn from a grid of 5 x 8 dots by a chip on the display, the **HD44780** controller. On its own it needs at least six of the Uno's pins. The display in the kit has a small board soldered on its back, a **backpack**, that cuts that to two.

The backpack carries a **PCF8574**, a chip that turns two wires into eight outputs, and it talks **I2C** (said "I squared C"). I2C is a bus: two wires shared by many devices.

- **SDA** carries the data, one bit at a time.
- **SCL** carries the clock, a tick for each bit, so both ends know when to read.

Every device on the bus has its own 7-bit **address**. The board starts each message with an address, and only the device with that address answers. A PCF8574 backpack is usually at **0x27**. One with the PCF8574A chip is at **0x3F**. The `0x` means the number is written in hexadecimal: 0x27 is 39 and 0x3F is 63.

### Scene: i2c (address: 0x27, rw: write)

The board starts a message to 0x27: SDA falls while SCL is high, then the seven address bits go out highest first, one per SCL tick, then a 0 for write. On the ninth tick the backpack pulls SDA low to answer, the ACK. Turn the answer off to see the NACK that an empty address gives.

When you are not sure of an address, an **I2C scanner** finds it: it calls every address from 1 to 126 in turn and prints the ones that answer with an ACK. The lesson's sketch runs one before it touches the screen, so a wrong address shows up at once.

A **library** is code someone else wrote for a part, ready to include. The LiquidCrystal I2C library knows how to drive an HD44780 through a PCF8574, so the sketch only says what text goes where.

### Good practice

- Keep I2C wires short, under about 30 cm on a breadboard, and the two bus wires together.
- I2C needs pull-up resistors on SDA and SCL. This backpack has them. A bare chip needs about 4.7 kOhm on each line, once on the bus.
- Check the answer of every call that can fail: the scanner only prints an address when `Wire.endTransmission()` returns 0, which means a device replied.

### The deeper idea

The PCF8574's eight outputs drive the display's control lines and four of its data lines. Each character goes over as two 4-bit halves, and each half takes three short I2C messages of two bytes each, about 0.2 ms apiece, so one character takes about 1.3 ms at the bus's standard 100 kHz. That is fast enough for text, too slow to redraw the whole screen hundreds of times a second.

I2C devices only ever pull a line low. A **pull-up resistor** on each line pulls it back high. The backpack has its own, usually 4.7 kOhm to 5 V, so you add none.

The three small pads marked A0, A1 and A2 on the backpack set the low three bits of the address. All open gives 0x27 (or 0x3F). Bridging a pad with solder sets that bit to 0, so two displays can share one bus at, say, 0x27 and 0x26.

The display's logic needs 4.5 to 5.5 V, so it runs from the 5V pin. Its backlight draws about 20 to 30 mA from that pin, which is a supply pin, not an output, so that is fine.

## Wire

- LCD `GND` -> GND.
- LCD `VCC` -> 5V.
- LCD `SDA` -> A4.
- LCD `SCL` -> A5.

### Scene: pinout

On the Uno, the I2C bus lives on A4 (SDA) and A5 (SCL), the two lit signal pins. No other pins can do it in hardware. An Uno R3 also has pins marked SDA and SCL near AREF. They are the same two signals, so either place works.

Before any of this compiles, install the library: open your upload tool's library manager, search for LiquidCrystal I2C and install version 1.1.2, the one these lessons are built with.

## Code

```cpp
#include <Wire.h>
#include <LiquidCrystal_I2C.h>
```

`Wire` is the I2C library that comes with the board. `LiquidCrystal_I2C` is the one you installed. `#include` pulls each one in.

```cpp
LiquidCrystal_I2C lcd(LCD_ADDRESS, 16, 2);
```

Makes one display object, at address 0x27, with 16 columns and 2 rows. If the scanner says 0x3F, change `LCD_ADDRESS`.

```cpp
Wire.beginTransmission(address);
if (Wire.endTransmission() == 0) {
```

The scanner. `endTransmission` sends the address and returns 0 when a device answers it with an ACK. The sketch prints each one it finds as `I2C device at 0x27`.

### Scene: i2c (address: 0x3F, ack: no)

The scanner calling 0x3F on this bus. Nothing has that address, so nothing pulls SDA low on the ninth tick: a NACK, and `endTransmission` returns 2 instead of 0, so the scanner prints nothing for it.

```cpp
lcd.init();
lcd.backlight();
lcd.setCursor(0, 0);
lcd.print("Hello, Omni Den");
```

`init` sets the display up and clears it. It waits about a second while it does, which is why the text appears a moment after the scan. `backlight` turns the light on. `setCursor(column, row)` moves to a place, both counted from 0, and `print` writes text from there. The sketch then does the same on row 1 and prints what it wrote to the serial monitor too, so the check can read it.

## Simulate

Run it. The serial monitor shows the scan and the two lines, and the LCD in the drawing shows the text. Change `LCD_ADDRESS` to 0x3F and run again: the scanner still finds 0x27, but the screen stays blank, because nothing answers at 0x3F.

The check reads the serial port for the scan line `I2C device at 0x27` and the two lines the sketch says it wrote.

## Build

Wire it, install the library, flash the lesson and open the serial monitor.

- If the scanner finds nothing, check SDA is on A4 and SCL on A5 (swapped is the most common mistake) and that VCC and GND are on.
- If it finds 0x3F, put that in `LCD_ADDRESS` and flash again.
- If the backlight glows but there is no text, or only a row of solid blocks, turn the blue contrast pot on the back slowly with a small screwdriver until the text appears.
- If there is no backlight at all, check the little jumper beside the pins on the backpack is in place.

## Try it

Three things a screen does beyond fixed text: a number that changes, a character of your own and a line that scrolls.

## Done

You found a device's I2C address with a scanner, installed and included a library, and wrote text to chosen places on the screen. Next, a relay module switches a separate circuit.
