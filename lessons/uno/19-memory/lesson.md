---
id: uno-19
track: uno
number: 19
title: Flash, RAM and a count that survives power off
board: uno
goal: Tell the ATmega328P's three memories apart, keep a boot count in EEPROM, keep text out of RAM with F(), and print how much RAM is free.
parts: []
datasheet: ATmega328P datasheet, the "AVR Memories" chapter, the parts on the SRAM data memory and the EEPROM, which give the EEPROM's write endurance.
check:
  kind: serial
  run_ms: 2000
  steps:
    - {at_ms: 1000, reset: true}
  lines: ["Boot count: 1", "/Free RAM: \\d+ bytes/", "Boot count: 2", "/Free RAM: \\d+ bytes/"]
  prompt: Open the serial monitor at 9600 baud, then press the board's reset button once. The boot count goes up by one.
quiz:
  - question: What does an EEPROM byte that was never written read?
    choices: ["0", "255", "Something different on every board"]
    answer: 1
    why: Erasing sets every bit of a cell to 1, and eight 1 bits make 255.
  - question: 'What does F("Boot count: ") do?'
    choices:
      - Keeps the text in flash, so it takes no RAM
      - Makes the text print faster
      - Saves the text in EEPROM
    answer: 0
    why: Without F() the text is copied from flash into RAM when the board starts, and stays there the whole time the sketch runs.
  - question: A sketch writes the same EEPROM byte 100 times a second. Roughly how soon does it pass 100 000 writes?
    choices: [About 17 minutes, About 3 days, About 3 years]
    answer: 0
    why: 100 000 writes / 100 writes a second = 1000 seconds, about 17 minutes. Never write EEPROM in loop() without a reason.
---

## Learn

The ATmega328P on the Uno has three memories, each built for a different job:

- **Flash, 32 KB:** holds the program. It keeps its contents with the power off, and it is written when you upload. The bootloader, the small program that takes the upload over USB, uses 0.5 KB, which leaves 32 256 bytes for sketches.
- **SRAM, 2 KB:** holds the variables while the sketch runs. It is fast and can be written any number of times, and it forgets everything when the power goes or the board resets. 2048 bytes is not much: one `int` is 2 of them.
- **EEPROM, 1 KB:** 1024 bytes that the sketch itself can write, and that keep their values with the power off. It suits settings and counters. Each byte wears out after about 100 000 writes, and one write takes about 3.3 ms.

### Scene: memory-map (globals: 192)

The three memories side by side. Switch to to-scale to see how small 2 KB of SRAM is next to 32 KB of flash: a sixteenth. The 192 bytes of globals are what the compiler reports for this lesson, below.

`EEPROM.read(address)` reads one byte, from address 0 to 1023, and `EEPROM.write(address, value)` writes one. A byte that was never written reads 255, because erasing a cell sets all eight of its bits to 1. So the boot counter treats 255 as "never started", adds one, and writes it back.

Text in quotes is part of the program, so it starts out in flash, but the program's startup code copies every piece of text into RAM when the board starts, so `print` can find it there. Wrapping it in `F()` tells `print` to read it straight from flash instead, and that RAM stays free.

### Good practice

- Keep fixed text in flash with `F()`, and avoid `String` objects that grow and shrink on a board with 2 KB of RAM.
- Write EEPROM only when the value has changed, since each cell wears out after about 100 000 writes.

### The deeper idea

SRAM has three parts. The global variables sit at the bottom. Above them is the **heap**, which grows up as the program asks for memory while it runs (a `String` lives there). At the very top is the **stack**, which grows down: every function call puts its local variables and its way back on it, and takes them off again when it returns. The gap between the heap and the stack is the free RAM, and `freeRam()` measures it by taking the end of the heap from `SP`, the stack pointer. If the two ever meet, variables overwrite each other and the sketch crashes in strange ways, with no error message.

The compiler reports the start of this. Compiling the lesson prints "Global variables use 192 bytes (9%) of dynamic memory", where dynamic memory is the SRAM. That leaves 1856 bytes for the heap and the stack, and `freeRam()` prints 1853, because `setup()` already has a few bytes on the stack.

## Wire

Nothing to wire: the board alone, on USB. Everything happens inside the chip, and the results come out over the serial link.

## Code

```cpp
byte count = EEPROM.read(BOOT_COUNT_ADDRESS);
if (count == ERASED) {
  count = 0;
}
count++;
EEPROM.write(BOOT_COUNT_ADDRESS, count);
```

This runs once, in `setup()`, so each boot costs the byte one write. A `byte` holds 0 to 255. Boot 255 stores 255, which the next boot reads as "never started", so the count starts over at 1. Exercise 2 keeps a bigger number.

```cpp
Serial.print(F("Boot count: "));
```

`F()` keeps the text in flash. Take the three `F()` out and run it again: free RAM drops by 30 bytes, the size of the three texts.

```cpp
int heapEnd = __brkval == 0 ? (int)&__heap_start : (int)__brkval;
return SP - heapEnd;
```

`__heap_start` is where the heap would start and `__brkval` is where it ends now, or 0 while nothing has used it. `SP` points at the next free byte of the stack, so the gap between the two is the free RAM.

## Simulate

Run it: the sketch prints `Boot count: 1` and the free RAM. Press the reset button and it prints `Boot count: 2`, because the simulator's EEPROM, like the real one, keeps its bytes through a reset. Its EEPROM starts out erased, with every byte at 255, as on a new board.

The check runs the sketch, presses reset at 1 s, and expects `Boot count: 1` and then `Boot count: 2`, each followed by a free RAM line.

## Build

Flash the lesson, open the serial monitor at 9600 baud, and press the reset button on the board a few times. The count goes up by one each time. Unplug the USB cable, plug it back in, and the count carries on from where it was.

Uploading a new sketch does not clear the EEPROM. If this board ran an EEPROM sketch before, the count starts higher than 1. To start over, upload a sketch whose `setup()` does `EEPROM.write(0, 255);` once, then upload the lesson again.

## Try it

Three changes, all on the board alone. Each has its own check.

## Done

You used flash for the program and the text, SRAM for variables that vanish at reset, and EEPROM for a count that stays, and you measured the gap between the heap and the stack. Next, SPI and a shift register, which turn three pins into eight outputs.
