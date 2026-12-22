---
id: uno-16
track: uno
number: 16
title: A motion alarm with three states
plan: 16
board: uno
goal: Build a motion alarm as a state machine, idle, armed and triggered, with a PIR sensor, an arm button, a siren on a passive buzzer and the state on the LCD.
parts:
  - {name: PIR motion sensor HC-SR501, kind: pir}
  - {name: Push button, kind: button}
  - {name: Passive piezo buzzer, kind: buzzer}
  - {name: 16x2 LCD with I2C backpack, kind: lcd1602_i2c}
datasheet: HC-SR501 datasheet, the parts on the trigger jumper (H and L) and the time delay pot.
check:
  kind: serial
  run_ms: 5000
  steps:
    - {at_ms: 1500, press: btn}
    - {at_ms: 1700, release: btn}
    - {at_ms: 2500, set: pir, control: motion, value: true}
    - {at_ms: 3000, set: pir, control: motion, value: false}
    - {at_ms: 4000, press: btn}
    - {at_ms: 4200, release: btn}
  lines: ["State: idle", "State: armed", "State: triggered", "State: idle"]
  prompt: >-
    Open the serial monitor at 9600 baud and wait a minute for the PIR to
    settle. Step out of its view, press the button to arm, wave a hand in
    front of the PIR, then press the button to stop the siren.
quiz:
  - question: The alarm is armed and the PIR output goes HIGH. What does the sketch do?
    choices:
      - Nothing until the button is pressed
      - It goes to triggered and the siren starts
      - It goes back to idle
    answer: 1
    why: In the armed state a HIGH from the PIR is the event that leads to triggered, and enter() starts the siren on the way in.
  - question: Why does every change of state go through enter()?
    choices:
      - It makes the sketch run faster
      - The screen, the buzzer and the serial line are set in one place, so they always match the state
      - The board needs a function called enter()
    answer: 1
    why: If each change set the screen and buzzer itself, sooner or later one path would forget, and the screen would say one thing while the alarm did another.
  - question: You arm the alarm while standing in front of the PIR. What happens?
    choices:
      - It goes off straight away, because the PIR already sees you
      - It waits until you have left
      - It refuses to arm
    answer: 0
    why: Armed reads the PIR on the very next pass of loop(), and the PIR's output is already HIGH. Exercise 1 adds a delay to leave the room.
---

## Learn

This lesson puts the earlier ones together: the PIR from lesson 10, the buzzer from lesson 11, the LCD from lesson 13 and the debounced button from lesson 07. The learning plan sets it as a checkpoint: once you have read it, close it and build the alarm again from memory.

An alarm does different things at different times. A movement means nothing while it is off and everything while it is on. Mixing that into one tangle of `if`s gets confusing fast. A **state machine** sorts it out: the alarm is always in exactly one **state**, and each state decides what each **event** (a press, a movement, a timeout) does. Moving from one state to another is a **transition**.

| State | A press | The PIR sees movement |
| --- | --- | --- |
| idle | -> armed | nothing |
| armed | -> idle | -> triggered |
| triggered | -> idle | nothing, the siren is already on |

In the sketch the states are an `enum`, a list of names the compiler turns into numbers, and `loop()` is one `switch` with a `case` per state. Each `case` only looks for the events that matter in that state.

### Good practice

- Write a sketch that does several things as a state machine, with one place where each state starts, so every path through it is easy to follow.
- For a sketch that must never hang, such as an alarm, the chip's watchdog timer restarts the board when `loop()` stops coming round. It is taught with the boards that rely on it, and worth knowing it is there.

### The deeper idea

Every transition goes through one function, `enter()`: a named piece of code that runs when `loop()` calls it, with the new state in its brackets. It sets the screen, the buzzer and the serial line for the new state. Each state's look is then written once. A new state, such as a delay to leave the room, is a new name, a new `case` in `enter()` and a new `case` in `loop()`, and nothing else changes.

None of the states waits. The siren swaps notes by checking `millis()`, as in lesson 08, so `loop()` keeps running and a press counts about 50 ms after it lands, once the debounce time has passed, even while the siren sounds.

## Wire

- PIR VCC -> 5V. PIR OUT -> pin 2. PIR GND -> GND.
- Pin 3 -> one leg of the button. The button's other leg -> GND.
- Pin 8 -> passive buzzer + (the longer leg, or the side marked +). Buzzer - -> GND.
- LCD GND -> GND. LCD VCC -> 5V. LCD SDA -> A4. LCD SCL -> A5.

### Scene: pinout

The five signal pins this alarm uses, lit on the header: pin 2 for the PIR, pin 3 for the button, pin 8 for the buzzer, and A4 and A5 for the LCD. The PIR and the LCD share the 5V pin, and everything shares GND.

The HC-SR501 runs on 4.5 to 20 V, so 5 V suits it, and its output is 3.3 V when it sees movement. The Uno counts anything above 0.6 x 5 V = 3.0 V as HIGH, so 3.3 V reads HIGH with a little room to spare. The PIR drives its output both ways, so pin 2 needs no pull-up.

The button uses the pin's own pull-up, as in lesson 06. `tone()` uses timer 2, which also makes the PWM on pins 3 and 11. Pin 3 is only read here, so the two do not clash. A piezo buzzer draws almost nothing from pin 8. A magnetic buzzer, a small coil you can hear rattle at low notes, takes too much current for a pin: drive that kind through the transistor from lesson 12. The LCD's backlight takes about 20 to 30 mA from the 5V pin, not from an I/O pin.

## Code

```cpp
enum State { IDLE, ARMED, TRIGGERED };
State state = IDLE;
```

Three names for the three states. `state` holds the one the alarm is in now.

```cpp
void enter(State next) {
  state = next;
  switch (next) {
    case TRIGGERED:
      show("MOTION!", "Press to stop");
      Serial.println("State: triggered");
      tone(BUZZER_PIN, SIREN_HIGH_HZ);
      break;
```

Each case sets everything the state shows. The serial line lets you, and the check, follow the alarm from the computer.

```cpp
case ARMED:
  if (pressed) {
    enter(IDLE);
  } else if (digitalRead(PIR_PIN) == HIGH) {
    enter(TRIGGERED);
  }
  break;
```

The armed state has two ways out. The press comes first, so pressing the button while the PIR sees you disarms the alarm rather than setting it off.

```cpp
if (millis() - buttonChangedMs >= DEBOUNCE_MS && reading != stableButton) {
  stableButton = reading;
  return stableButton == LOW;
}
```

`buttonPressed()` hands its answer back to `loop()` with `return`: true only after the reading has held still for 50 ms, and only once per press, so one press never arms and disarms in one go.

## Simulate

Run it and the LCD shows "Alarm off" about a second after the start, because `lcd.init()` waits that long for the screen to power up. Press the button and the LCD shows "Armed". Turn on Motion on the PIR and it shows "MOTION!" and the buzzer plays its two-note siren. Press again for "Alarm off". The simulated sensor warms up in a second here so the run stays short. The real one takes about a minute, and its output can go HIGH on its own while it does. Unwire the PIR's OUT and pin 2 floats: the simulator reads it as noise and the alarm goes off with nobody in the room, which is lesson 06's floating input at work.

### Scene: timing (pins: D3 D2 D8, from_ms: 1000, to_ms: 5000)

The check's run, one lane per pin. Pin 3 drops at 1500 ms, a press: idle -> armed. Pin 2 rises at 2500 ms, the PIR sees movement: armed -> triggered, and pin 8 fills with the siren's notes. Pin 3 drops again at 4000 ms: triggered -> idle, and pin 8 goes quiet. The PIR's output stays high for a while after the movement stops, and nothing happens, because idle ignores it.

The check arms the alarm, moves in front of the sensor, and stops the siren with the button, and reads the serial port for `State: idle`, `State: armed`, `State: triggered` and `State: idle`, in that order.

## Build

Wire it on the breadboard and flash the lesson. The PIR needs about a minute after power-up to settle, and it can fire on its own during that time. Set its trigger jumper to H, so the output stays HIGH while movement goes on, and turn the time pot fully anticlockwise, so the output drops back after a few seconds.

Open the serial monitor at 9600 baud. Step out of the PIR's view, press the button and watch for `State: armed`, then wave a hand in front of the PIR. If it goes off the moment you arm it, the PIR still sees you or has not settled. If it never goes off, check that PIR OUT goes to pin 2, and turn the sensitivity pot clockwise. If the LCD stays blank, turn the contrast pot on its backpack and check the address, as in lesson 13.

## Try it

Two changes to the state machine, both on the same circuit. Each adds a timer to a state.

## Done

You built an alarm as a state machine: three states, the events each one listens for, and one `enter()` that keeps the screen, the buzzer and the serial line in step. Next, arrays and functions, which turn five copies of the same code into one loop.
