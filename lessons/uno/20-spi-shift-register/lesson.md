---
id: uno-20
track: uno
number: 20
title: SPI and a shift register drive eight LEDs
board: uno
goal: Send bytes over SPI with SPI.transfer to a 74HC595 shift register, and drive eight LEDs from three pins.
parts:
  - {name: 74HC595 shift register, kind: shift_register_74hc595}
  - {name: LED, kind: led, count: 8}
  - {name: 1 kOhm resistor, kind: resistor, count: 8}
  - {name: 100 nF capacitor, kind: capacitor}
safety: >-
  Use 1 kOhm resistors on the LEDs, not 220 Ohm. Eight LEDs at 13.6 mA would
  push 109 mA through the 74HC595's VCC pin, over its 70 mA maximum. Put the
  chip in with its notch on the pin 1 end, and check VCC and GND twice before
  you plug in the USB cable: a chip powered backwards heats up and dies.
datasheet: 74HC595 datasheet, the pin description table, the timing diagram, and the absolute maximum ratings (the current per output and through VCC and GND).
check:
  kind: serial
  run_ms: 3500
  lines:
    - Shift register ready.
    - "Pattern: 11111111"
    - "Pattern: 10101010"
    - "Pattern: 01010101"
    - "Pattern: 11110000"
    - "Pattern: 00001111"
    - "Pattern: 00000000"
  prompt: >-
    Open the serial monitor at 9600 baud. Every half second the row of LEDs
    shows the printed pattern, with the LED on Q7 at the left: all on, every
    other one, the other half, the left four, the right four, then all off.
quiz:
  - question: What does a rising edge on the latch pin (RCLK) do?
    choices:
      - Copies the eight shifted bits to the outputs, all at once
      - Clears all eight outputs
      - Sets how fast the bits shift in
    answer: 0
    why: The bits shift in behind the scenes, and the outputs change only when the latch copies them over, so the LEDs never show bits sliding past.
  - question: What does SPI.transfer(0b10101010) give back?
    choices:
      - Nothing, it only sends
      - The byte that came in on the data in line while it sent
      - The same byte it sent
    answer: 1
    why: SPI sends and receives at the same time, one bit each way per clock pulse. Here nothing drives data in, so the byte it gives back means nothing.
  - question: Why 1 kOhm resistors and not 220 Ohm?
    choices:
      - Eight LEDs at 13.6 mA make 109 mA, over the 74HC595's 70 mA through VCC
      - LEDs with 220 Ohm are too bright to read the pattern
      - The 74HC595 only gives 3.3 V
    answer: 0
    why: With 1 kOhm each LED takes (5 V - 2 V) / 1000 Ohm = 3 mA, and all eight take 24 mA, well inside the chip's limit.
---

## Learn

The Uno has 20 input and output pins, and eight LEDs would take eight of them. A **shift register** turns three pins into eight outputs. The **74HC595** takes bits in one at a time, in a row: each time its clock pin rises, every bit moves along one place and a new bit comes in at the start. After eight clock pulses it holds a whole byte. A byte is eight bits, and the sketch writes one as `0b` and its bits, such as `0b10101010`, with bit 7 on the left and bit 0 on the right. Then one pulse on its **latch** pin copies all eight bits to its outputs, Q0 to Q7, at the same moment.

Sending bits one at a time over a clock wire is exactly what **SPI** does. SPI (serial peripheral interface) is a bus, a set of shared wires, with four lines:

- **Clock** (SCK, pin 13): the Uno pulses it once per bit, so both sides agree on when each bit is ready.
- **Data out** (MOSI in the datasheet, pin 11): bits from the Uno to the device.
- **Data in** (MISO in the datasheet, pin 12): bits from the device back to the Uno, at the same time.
- **Chip select** (any pin, pin 10 here): one wire per device. The Uno pulls it LOW to talk to that device. With several devices on the same clock and data wires, chip select says which one is listening.

The ATmega328P has SPI hardware built in, so `SPI.transfer(bits)` sends a whole byte in 8 microseconds at 1 MHz while the sketch waits. It sends and receives at once: what comes back is the byte that arrived on data in, which here is nothing, because the 74HC595 has no SPI output.

The 74HC595's latch pin works like a chip select: LOW while the byte goes in, HIGH to show it. That makes pin 10 the one to use, since it is also the pin the SPI hardware treats as its own chip select.

### Good practice

- A chip straddles the centre channel, and gets a 100 nF capacitor from its VCC pin to GND, as close to the pins as it will go.
- Add up the current: eight LEDs on one chip share its 70 mA limit through VCC, so pick resistors for the total, not only for one LED.

### The deeper idea

Inside, the 74HC595 is two 8-bit registers. The **shift register** takes the bits from SER, one per rising edge on SRCLK. The **storage register** drives the outputs, and copies the shift register on a rising edge of RCLK. Sending bit 7 first (`MSBFIRST`) leaves bit 0 on Q0 and bit 7 on Q7 once all eight are in.

The last stage of the shift register also comes out on a pin of its own, Q7' (pin 9). Wire it to the SER pin of a second 74HC595, share the clock and the latch, and two `SPI.transfer` calls fill 16 outputs from the same three pins. The first byte sent ends up in the far chip.

## Wire

The chip straddles the centre channel, its two rows of pins in rows e and f, so no two of its pins share a strip. Turn it so its notch is at the right end: pin 1 is then at the top right, pins 1 to 8 run right to left along row e, and pins 9 to 16 run left to right along row f. Q7 to Q1 then come out in order from the left, the order the LEDs go in.

- 74HC595 pin 16 (VCC) -> 5V, and pin 8 (GND) -> GND.
- A 100 nF capacitor across the 5V and GND rails, right beside the wire from pin 16, as close to the chip as it goes. It holds a little charge for the moments when several outputs switch at once.
- 74HC595 pin 13 (OE, output enable) -> GND, so the outputs are always on.
- 74HC595 pin 10 (SRCLR, shift register clear) -> 5V, so the register is never cleared.
- 74HC595 pin 14 (SER, serial data) -> Uno pin 11.
- 74HC595 pin 11 (SRCLK, the shift clock) -> Uno pin 13.
- 74HC595 pin 12 (RCLK, the latch) -> Uno pin 10.

### Scene: pinout

The three signal pins, lit on the header. Pins 11 and 13 are fixed: they are the SPI hardware's data out and clock, and no other pins can be. Pin 10 is the latch. Pin 12, the SPI hardware's data in, stays free, because the 74HC595 sends nothing back.

The eight outputs, each the same way:

- Q0 (pin 15), and Q1 to Q7 (pins 1 to 7) -> a short jumper to the LED's own column -> 1 kOhm resistor across the channel -> LED long leg. Every LED short leg -> GND.

Put the LEDs in a row with Q7's at the left and Q0's at the right, so the row reads the same as the printed pattern. With the chip turned this way, each jumper runs from its output to the next LED along, and no wire crosses another. Q0 comes out on the bottom row of the chip, so its jumper runs along row g and its resistor lies along row h.

Each LED takes (5 V - 2 V) / 1000 Ohm = 3 mA, plenty to see, and all eight take 8 x 3 = 24 mA. The 74HC595 can give up to 35 mA on any one output but only 70 mA through its VCC pin for all of them together, and those are the absolute maximums. 220 Ohm resistors would give 13.6 mA each and 109 mA in all, which is why this lesson uses 1 kOhm. The Uno's built-in LED on pin 13 shares the clock line, so it may flicker faintly while the bytes go out.

## Code

```cpp
const SPISettings SHIFT_REGISTER(1000000, MSBFIRST, SPI_MODE0);
```

The speed, 1 MHz, the bit order, and the mode. Mode 0 means the clock rests LOW and each bit is read as the clock rises, which is what the 74HC595 does.

```cpp
SPI.beginTransaction(SHIFT_REGISTER);
digitalWrite(LATCH_PIN, LOW);
SPI.transfer(bits);
digitalWrite(LATCH_PIN, HIGH);
SPI.endTransaction();
```

`beginTransaction` sets the bus up for this device, which matters once several devices with different settings share it. The latch goes LOW, eight bits go out, and the latch's rise shows them on the LEDs.

### Scene: spi (byte: 2, from_ms: 0, to_ms: 3500)

The second byte of the lesson's run, 0xFF for all on, from the simulator's pin history. The latch on pin 10 goes LOW, then pin 13 clocks eight times at 1 MHz, one bit a microsecond, while pin 11 holds each bit for the 74HC595 to read on the rising edge. Nothing drives pin 12, so `SPI.transfer` gives back 0xFF. The latch rises after the eighth clock and the LEDs change.

```cpp
pinMode(LATCH_PIN, OUTPUT);
digitalWrite(LATCH_PIN, HIGH);
SPI.begin();
writeLeds(0);
```

While pin 10 is an input, a LOW on it switches the Uno's SPI hardware from sending to listening. As an output it stays under the sketch's control. The register holds random bits at power-up, so the first thing written is all zeros.

## Simulate

Run it and watch the row of LEDs: each pattern lights as it prints. The chip's state shows the byte in its shift register and the byte latched on its outputs, so you can see that `SPI.transfer` changes only the shift register, and the outputs change at once when pin 10 rises. Swap the 1 kOhm resistors for 220 Ohm ones with every LED lit and the simulator flags the current through the chip's VCC pin, over its 70 mA limit.

The check reads the serial port for `Shift register ready.` and the six patterns in order. On the real board, check by eye that the row matches each pattern as it prints.

## Build

Put the chip across the middle gap of the breadboard and wire its power, the capacitor, OE and SRCLR first. Then the three signal wires, then the eight LEDs. Flash the lesson and open the serial monitor at 9600 baud.

If no LED ever lights, check that the chip's pin 13 (OE) goes to GND and its pin 10 (SRCLR) to 5V. If the LEDs show random patterns that never change, the latch or the clock wire is on the wrong pin. If the patterns are there but mirrored, the LED row is the other way round: Q7's LED goes on the left. If one LED never lights, turn it round.

## Try it

Two changes on the same wiring. Each writes new bytes to the same eight LEDs.

## Done

You sent bytes over SPI with `SPI.transfer`, used a latch to change eight outputs at once, and drove eight LEDs from three pins, inside the chip's current limit. The same four lines drive displays, SD cards and radio modules, each with its own chip select, so the next SPI part you meet wires up the same way. Next, lesson 21: powering servos and motors safely.
