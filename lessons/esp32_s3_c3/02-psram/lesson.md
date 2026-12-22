---
id: esp32_s3_c3-02
track: esp32_s3_c3
number: 2
title: PSRAM and big buffers
plan: 33
board: esp32s3
goal: Say what PSRAM is and when a project needs it, check that the board has it before relying on it, and work out where a large buffer such as a screen's frame can go.
parts: []
datasheet: ESP32-S3 Technical Reference Manual, "System and Memory" (internal SRAM and the external memory through the cache); ESP-IDF Programming Guide, "Support for External RAM".
check:
  kind: serial
  run_ms: 1000
  lines:
    - "/PSRAM: \\d+ bytes.*/"
    - "/Internal RAM: \\d+ bytes free, largest block \\d+ bytes/"
    - "/Frame buffer of 153600 bytes: (PSRAM|internal RAM|too big for any free block)/"
  prompt: >-
    Turn PSRAM on in the board settings, flash the lesson and open the
    serial monitor. An N16R8 prints about 8 MB of PSRAM, and the frame
    buffer goes in PSRAM.
quiz:
  - question: How big is the frame buffer of a 320 by 240 screen with 16-bit colour?
    choices: ["76,800 bytes", "153,600 bytes", "230,400 bytes"]
    answer: 1
    why: 320 x 240 = 76,800 pixels, and 16-bit colour is 2 bytes a pixel, so 76,800 x 2 = 153,600 bytes.
  - question: The internal RAM has 290 KB free, but the largest block is 110 KB. Can it hold a 150 KB buffer?
    choices:
      - Yes, 290 KB is more than 150 KB
      - No, a buffer needs one block that holds all of it
      - Only if Wi-Fi is off
    answer: 1
    why: A buffer is one piece of memory with no gaps. The free memory is split into pieces, and none of them is 150 KB.
  - question: Which buffer should stay in the internal RAM, not in PSRAM?
    choices:
      - The pixels of a photo to show on a screen
      - A small buffer an interrupt fills with samples, which must never wait
      - A long text received from the internet
    answer: 1
    why: PSRAM is slower and is reached through the cache, which stops for a moment while the flash is written. Anything that must never wait belongs in the internal RAM.
---

## Learn

The ESP32-S3 has 512 KB of RAM inside the chip, the **internal SRAM**. Some of it holds the Wi-Fi and Bluetooth software, so a sketch has about 300 KB to use. That is 150 times the Uno's 2 KB, and still not enough for some jobs.

**PSRAM** is a second RAM chip, packed into the module beside the flash. PS stands for pseudo-static: it is the cheap, dense kind of RAM a computer uses, with the refreshing it needs done inside it, so it looks like plain RAM to the S3. The N16R8 module has 16 MB of flash and 8 MB of PSRAM, the R8 in its name. 8 MB is 8,388,608 bytes, sixteen times the internal SRAM.

PSRAM is slower. It sits on a bus outside the chip, eight data lines wide on the N16R8 (**octal**), and the S3 reaches it through its **cache**, a small fast copy of the parts used most. Reading the same part again and again is quick, because it comes from the cache. Reading a lot of new data is several times slower than the internal SRAM. And while the flash is being written, for Preferences or an update, the cache stops for a moment, and so does PSRAM.

PSRAM matters for anything big:

- a screen's **frame buffer**, the colour of every pixel kept in memory: 320 x 240 pixels at 2 bytes each is 153,600 bytes
- sound: a second at 16,000 samples of 2 bytes is 32,000 bytes
- a camera picture, or a long reply from a web service

PSRAM is not turned on by itself. In the board settings, PSRAM must be set to the module's kind, OPI PSRAM for the N16R8. With it on, the board's usual memory calls take large blocks from PSRAM, and `ps_malloc()` asks for PSRAM on purpose. With it off, or on a module without it, the sketch gets 0 and must cope.

### Scene: psram-map (buffer: 153600, psram: yes)

The 153,600-byte frame buffer with PSRAM on is bigger than 16 KB, so the board's memory calls put it in PSRAM: that is the board settings' default, which keeps small blocks in the faster internal SRAM. Turn PSRAM off and it fits nowhere: the simulator's largest free internal block is 110,592 bytes. Slide the buffer under that to see it land in the internal SRAM.

**The simulator does not model PSRAM.** `ESP.getPsramSize()` reads 0 in it, as on a module with no PSRAM, and its interpreter has no `malloc()`, `ps_malloc()` or `new`. So this lesson's sketch makes no buffers: it asks how much memory there is and works out where each buffer would go. On a real N16R8 the same sketch finds the 8 MB.

### Good practice

- Check that PSRAM is there with `ESP.getPsramSize()` before relying on it, and have a plan for when it is not.
- Keep buffers that an interrupt or a time-critical task uses in the internal RAM. PSRAM can make them wait.
- Ask for big buffers once, in `setup()`, and keep them. Making and freeing them over and over splits the memory into pieces too small to use.
- Look at the largest free block, `ESP.getMaxAllocHeap()`, not only the total free, before asking for one big buffer.

### The deeper idea

Free memory is not one piece. As a program makes and frees blocks of different sizes, the gaps between them are scattered through the RAM, which is called **fragmentation**. The simulator shows it plainly: about 288 KB free in total, and the largest single block 110,592 bytes, so the 153,600-byte frame fits nowhere even though the total would hold it twice. PSRAM, with megabytes free in one piece, is the easy way out. Drawing the screen a strip at a time from a small buffer, as exercise 2 does, is the way that works on any board.

The S3 cannot run code from PSRAM as fast as from its internal RAM, and some jobs cannot use PSRAM at all, such as code that runs while the flash is being written. The board library takes care of that for its own code.

## Wire

Nothing to wire: this lesson uses the board alone. Plug the cable into the socket marked USB, as in lesson 1.

## Code

```cpp
const unsigned long FRAME_BYTES = SCREEN_WIDTH * SCREEN_HEIGHT * BYTES_PER_PIXEL;
```

320 x 240 x 2 = 153,600 bytes. Each constant says what it is, so a different screen means changing one number.

```cpp
unsigned long psram = ESP.getPsramSize();
if (psram > 0) {
```

0 means no PSRAM: the module has none, or it is turned off in the board settings.

```cpp
const char *placeFor(unsigned long bytes) {
  if (ESP.getFreePsram() >= bytes) return "PSRAM";
  if (ESP.getMaxAllocHeap() >= bytes) return "internal RAM";
  return "too big for any free block";
}
```

PSRAM first, because it has room to spare and keeps the internal RAM for what needs speed. Then the internal RAM, but only if one block holds the whole buffer.

## Simulate

Run it. The simulator has no PSRAM, so it prints `PSRAM: 0 bytes, none found`, about 294,912 bytes of internal RAM free with a largest block of 110,592, and `Frame buffer of 153600 bytes: too big for any free block`. That is what an S3 module without PSRAM would say.

The check reads the serial port for the three lines, with patterns that a real N16R8 passes too, where the frame goes in PSRAM.

## Build

Pick ESP32S3 Dev Module, set PSRAM to OPI PSRAM and the flash size to 16 MB for an N16R8, flash the lesson and open the serial monitor. It prints about 8,386,000 bytes of PSRAM (the board library keeps a little), and the frame buffer goes in PSRAM.

- If it prints 0 bytes of PSRAM, check the PSRAM setting. A module with no R in its name, such as an N8, has none.
- If the board will not start with PSRAM on, the setting is the wrong kind for the module: an R2 module uses quad PSRAM, QSPI, not OPI.

## Try it

Two changes. The first sizes a bigger screen, and the second plans for a board with no PSRAM.

## Done

You learned what PSRAM is: a second, slower RAM on the module, 8 MB on the N16R8, reached through the cache. You check it is there before relying on it, and look for one block big enough rather than the total free. Next, the RGB LED on the board.
