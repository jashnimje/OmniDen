---
id: esp32-12
track: esp32
number: 12
title: Preferences in flash
board: esp32
goal: Keep a setting in the ESP32's flash with Preferences, so it comes back after a reset or a power cut, and write it only when it changes.
parts:
  - {name: Push button, kind: button}
  - {name: Yellow LED, kind: led}
  - {name: 220 Ohm resistor, kind: resistor}
datasheet: ESP32 datasheet, "Memory" (the external flash and its sizes), then the chip maker's programming guide, the page on non-volatile storage, for how keys are kept and wear is spread.
check:
  kind: serial
  run_ms: 3000
  steps:
    - {at_ms: 500, press: btn}
    - {at_ms: 700, release: btn}
    - {at_ms: 1500, reset: true}
    - {at_ms: 2000, press: btn}
    - {at_ms: 2200, release: btn}
  lines: ["Saved level: 2", "Level 3 of 4, saved", "Saved level: 3", "Level 4 of 4, saved"]
  prompt: >-
    Open the serial monitor at 115200 baud. Press the button to change the
    brightness, then unplug the board and plug it back in. The lamp comes
    back at the brightness you left it on.
quiz:
  - question: The sketch calls prefs.getInt("level", 2) on a board that has never saved a level. What does it give?
    choices: [0, 2, An error]
    answer: 1
    why: The second value is the default, given back when the key was never written. That is how a fresh board starts on level 2.
  - question: Why does the sketch write the level only when a press changes it, not in every pass of loop()?
    choices:
      - Writing is not allowed in loop()
      - The flash wears out after a limited number of erases, and writing a thousand times a second would wear it out in under a day
      - The value would be lost
    answer: 1
    why: Each write uses up a little of the flash, and a full page must be erased before it is used again. A few writes a day last longer than the board, a thousand a second do not.
  - question: Two sketches on the same board both keep a key called "level". How do you stop them overwriting each other?
    choices:
      - Give each sketch its own namespace in prefs.begin()
      - Use putString in one and putInt in the other
      - It cannot be stopped
    answer: 0
    why: A namespace is a group of keys of its own. "level" in the "lamp" namespace and "level" in the "fan" namespace are two different keys.
---

## Learn

A variable lives in RAM and is gone when the power goes. On the Uno, lesson 19 kept values in the EEPROM, a small memory that keeps them with the power off. The ESP32 has no EEPROM. It keeps lasting values in its **flash**, the same 4 MB chip that holds the program, in a part of it set aside for settings.

### Scene: memory-map (board: esp32)

The ESP32 on the DevKitC has 4 MB of flash, 520 KB of SRAM inside the chip (its datasheet's figure), and no PSRAM on its WROOM-32 module. The settings part is 20 KB of the flash: five pages of 4 KB, the NVS row. Switch to to-scale to see how small it is beside the rest of the flash.

The **Preferences** library is how a sketch uses that part. It keeps values by name:

- `prefs.begin("lamp", false)` opens a **namespace** called `lamp`. A namespace is a group of keys that belongs to one sketch or one job, so two sketches never overwrite each other. `false` opens it to write as well as read.
- `prefs.putInt("level", 3)` keeps 3 under the **key** `level`. There are `put` and `get` calls for each type: `putBool`, `putUInt`, `putFloat`, `putString` and more.
- `prefs.getInt("level", 2)` gives back what was kept, or 2 when nothing was ever kept under that key. That second value is the **default**.

Names of namespaces and keys can be up to 15 characters.

Flash wears out. Each part of it can be erased about 100,000 times, and the library has to erase a part before it can use it again. So the sketch writes the level only when a press changes it, never in every pass of `loop()`.

This is also the right home for a setting typed in once, such as the board's name, the Wi-Fi network chosen in the setup page from lesson 6, or a broker password. The value is then in the board, not in the sketch, so the sketch can be shared, printed or put online without giving the password away.

### Good practice

- Write a value only when it changes, and never in every pass of `loop()`, so the flash lasts.
- One namespace per sketch or per job, so settings never overwrite each other.
- Always give `get` a sensible default, so a new board, or one whose settings were wiped, still works.
- Keep passwords and settings typed once in Preferences, out of the sketch, and give yourself a way to wipe them.

### The deeper idea

The settings part of the flash is 20 KB on the usual layout: five pages of 4 KB. The library never rewrites a value in place. Each `put` adds a new entry to the end of the current page and marks the old one as no longer used, and a page is erased only once every entry on it is used up. That spreads the wear over all five pages. A page holds 126 entries, so the five pages take about 630 writes before each has been erased once, and with 100,000 erases each they take about 63 million writes. Written once a second, that is about 2 years. Written in every pass of `loop()`, about a thousand times a second, it is under a day. Written when a person presses a button, it is longer than the board will live.

### Scene: nvs (writes: 630)

630 writes fill all five pages, 126 entries each, and none has been erased yet. Slide the writes past 630 and page 1 is erased and filled again, then page 2, and so on, so the wear spreads over all five.

A value in Preferences is out of the sketch, but not secret from someone holding the board: the flash can be read back over USB. The chip can encrypt its flash for that, which is beyond this track.

## Wire

- IO33 -> one leg of the button. The button's other leg -> GND.
- IO23 -> 220 Ohm resistor -> yellow LED long leg. LED short leg -> GND.

At full brightness the LED takes (3.3 V - 1.85 V) / (220 + 33 Ohm) = 5.7 mA, and the PWM from lesson 2 sets the average below that.

## Code

```cpp
prefs.begin(NAMESPACE, false);
level = prefs.getInt(LEVEL_KEY, FIRST_LEVEL);
```

Opens the `lamp` namespace and reads the level, or 2 the very first time.

```cpp
level = level == MAX_LEVEL ? 0 : level + 1;
showLevel();
prefs.putInt(LEVEL_KEY, level);
```

Each press steps the level from 0 to 4 and back to 0, sets the LED, and keeps the new level. This is the only write, once per press.

```cpp
ledcWrite(LED_PIN, level * 255 / MAX_LEVEL);
```

Turns the level into a PWM duty from 0 to 255, as in lesson 2: level 2 is 2 x 255 / 4 = 127, half brightness.

### Scene: pwm (duty: 50, hz: 5000, board: esp32)

Level 2 on the pin: high for half of each 200 us period. Slide the duty to 0, 25, 75 and 100 % for levels 0, 1, 3 and 4.

## Simulate

Run it. The serial monitor says `Saved level: 2` and the LED is at half brightness. Press the button and it steps up and says it saved the level. Press the simulator's reset: the sketch starts again and reads the level you left it on, not 2. Change `NAMESPACE` to `"lamp2"` and run again: a new namespace has nothing in it, so it starts at 2.

The simulator keeps Preferences across a reset, as the real flash does, but does not model wear. The check presses the button, resets the board, presses again, and reads the serial port for the saved level before and after the reset.

## Build

Install the ESP32 boards package if you have not yet. The Preferences library comes with it. Wire it, flash the lesson and open the serial monitor at 115200 baud. Press the button a few times, then unplug the board and plug it in again.

- If the level is always 2 after a restart, check that `prefs.begin` has `false`, which opens the namespace to write, and that `putInt` runs.
- Flashing a new sketch does not wipe the settings, so an old value can surprise you. Exercise 3 adds a way to wipe them.

## Try it

Three settings of your own: a count of the starts, a name typed in once, and a way back to the factory setting.

## Done

You kept a setting in flash with Preferences, in a namespace of its own, with a default for a fresh board, and wrote it only when it changed so the flash lasts. Settings typed once, passwords included, live here rather than in the sketch. Next, updating the board's program over Wi-Fi, safely.
