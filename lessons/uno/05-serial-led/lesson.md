---
id: uno-05
track: uno
number: 5
title: Control the LED from the serial monitor
plan: 5
board: uno
goal: Read a line of text from the serial monitor, match it against the commands on and off, switch the LED on pin 9, and reply.
parts:
  - {name: LED, kind: led}
  - {name: 220 Ohm resistor, kind: resistor}
safety: Keep the 220 Ohm resistor in series with the LED. Without it the LED pulls more than the pin's 40 mA limit and the LED or the pin can be damaged.
datasheet: ATmega328P datasheet, the "USART0" chapter, the part on frame formats. One character is a start bit, 8 data bits and a stop bit.
check:
  kind: pin
  run_ms: 2500
  steps:
    - {at_ms: 500, send: "on\n"}
    - {at_ms: 1500, send: "off\n"}
  expect:
    - {pin: D9, at_ms: 400, level: low}
    - {pin: D9, at_ms: 1000, level: high}
    - {pin: D9, at_ms: 2000, level: low}
  prompt: Open the serial monitor at 9600 baud with the line ending set to newline. Type on and the LED lights and the board replies LED on. Type off and it goes out.
quiz:
  - question: What does Serial.available() return?
    choices:
      - How many characters are waiting to be read
      - Whether the USB cable is plugged in
      - The baud rate the port runs at
    answer: 0
    why: Characters that arrive wait in a small buffer. Serial.available() says how many are there, and 0 means there is nothing to read yet.
  - question: Why does the sketch wait for a newline before it acts?
    choices:
      - The board cannot read letters, only line endings
      - To slow the LED down so it does not flicker
      - A command arrives one character at a time, and the newline marks its end
    answer: 2
    why: Serial.read() gives one character. Without an end marker, the sketch could act on "o" before the "n" of "on" has arrived.
  - question: What does strcmp(command, "on") give when command holds "on"?
    choices: ["1", "0", The text "on"]
    answer: 1
    why: strcmp gives 0 when the two texts are the same, and a number above or below 0 when they differ, so the test is strcmp(...) == 0.
---

## Learn

The USB cable carries text both ways. In lesson 01 the board sent lines to the serial monitor. Here you type into the monitor and the board reads it.

Text arrives one **character** (one letter, digit or symbol) at a time. The board keeps characters it has not read yet in a **receive buffer** that holds 64 of them. `Serial.available()` says how many are waiting, and `Serial.read()` takes the oldest one out. So the sketch checks for characters on every pass of `loop()`, and adds each one to a line of its own.

When you press Enter, the monitor sends the text and then a **newline**, the character written `'\n'`. That is how the sketch knows a command is complete. Set the monitor's line ending to newline. Some monitors send `'\r'` (carriage return) before the newline, and the sketch skips it.

The line is kept in a **char array**, a row of characters in memory, ended by a `'\0'` (a zero byte) that marks where the text stops. `strcmp(line, "on")` compares it with a fixed text and gives 0 when they are the same. One `if` per command, and an `else` at the end for anything the sketch does not know, which it says back so a typo is easy to spot.

### Good practice

- Read text into a fixed `char` array with a size limit, as this sketch does, rather than building a `String` a character at a time: on a 2 KB board a growing `String` breaks the memory into pieces it cannot reuse.
- Both ends of a serial link use the same speed and the same line ending.

### The deeper idea

At 9600 baud each character takes 10 bits on the wire.

### Scene: serial (byte: o, baud: 9600)

This is the letter o of `on` as one **frame**. Count the bits: a start bit, 8 data bits lowest first, and a stop bit make 10, each about 104 microseconds long.

So about 960 characters arrive each second, about 1 ms each. `on` plus the newline is in the buffer about 3 ms after you press Enter, long before you could notice.

`Serial.readString()` would also read text, but it waits until nothing new has come in for a whole second, so every command would feel slow. Building the line yourself acts the moment the newline lands.

The line holds at most 16 characters. Anything longer is cut off instead of written past the end of the array. Writing past the end of an array would overwrite whatever memory comes next, and the sketch would go wrong in ways that are hard to trace.

## Wire

- Pin 9 -> 220 Ohm resistor -> LED long leg (the anode).
- LED short leg (the cathode, the flat side of the rim) -> GND.

The lesson 02 circuit. Pin 9 is a PWM pin, which exercise 3 uses for brightness. The LED takes (5 V - 2 V) / 220 Ohm = 13.6 mA on paper, about 12 mA on a real board. Pins 0 and 1 carry the serial link to the computer, so nothing is wired to them.

## Code

```cpp
while (Serial.available() > 0) {
  char c = Serial.read();
```

Takes every character that is waiting, one at a time. When none are left, `loop()` ends and starts again, and checks once more.

```cpp
if (c == '\n') {
  line[lineLength] = '\0';
  runCommand(line);
  lineLength = 0;
} else if (lineLength < LINE_MAX) {
  line[lineLength] = c;
  lineLength++;
}
```

A newline ends the text with `'\0'`, hands the line to `runCommand`, and empties the line for the next one. `runCommand` is a **function**: a named block of code the sketch defines below `loop()`, which runs each time `loop()` calls it, the way `digitalWrite` does. Lesson 17 shows how to write your own. Any other character is added to the end, as long as there is room.

```cpp
if (strcmp(command, "on") == 0) {
  digitalWrite(LED_PIN, HIGH);
  Serial.println("LED on");
}
```

The command `on` lights the LED and says so. `off` is the same with `LOW`, and anything else gets `Unknown command:` and the text back.

## Simulate

Run it, then type `on` in the serial panel and send it. The LED lights and the panel shows `LED on`. Send `off`, then send `ON` in capitals: the board replies `Unknown command: ON`, because `strcmp` counts capitals as different letters.

The check types `on` at 0.5 s and `off` at 1.5 s, and reads pin 9 before (low), between (high) and after (low).

### Scene: timing (pins: D9, from_ms: 0, to_ms: 2500)

Pin 9 during the check: low until `on` lands just after 0.5 s, high until `off` lands just after 1.5 s, then low again.

## Build

Flash the lesson, open the serial monitor at 9600 baud, and set the line ending to newline. Type `on` and press Enter. If nothing happens, the line ending is probably set to none: the board is still waiting for the end of the command. If the reply is `Unknown command: on` with a stray space, check for a space typed before or after the word.

## Try it

Three new commands for the same circuit: one blinks, one reports, and one sets the brightness. Each has its own check.

## Done

You read characters from the receive buffer, built them into a line, ended it at the newline, and matched it against commands with `strcmp`. Next, a push button lights the LED, the first time the board reads the world instead of the keyboard.
