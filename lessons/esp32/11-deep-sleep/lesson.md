---
id: esp32-11
track: esp32
number: 11
title: Deep sleep and a battery budget
plan: 30
board: esp32
goal: Put the ESP32 into deep sleep, wake it with a timer or a button, keep a count across wakes in RTC memory, and work out how long a battery lasts.
parts:
  - {name: Push button, kind: button}
  - {name: Green LED, kind: led}
  - {name: 220 Ohm resistor, kind: resistor}
safety: >-
  This lesson runs on USB. When you move a build to a lithium battery, use
  a protected cell with its own charger, never short its leads, never
  crush or puncture it, and never wire it straight to the 3V3 pin: a full
  cell gives 4.2 V, more than the chip takes.
datasheet: ESP32 datasheet, "Power Consumption by Power Modes" in the "RTC and Low-Power Management" section, and the table of RTC GPIOs.
check:
  kind: serial
  run_ms: 8000
  steps:
    - {at_ms: 7000, press: btn}
    - {at_ms: 7300, release: btn}
  lines: ["Boot 1: woke by power on", "Boot 2: woke by the timer", "Boot 3: woke by the button"]
  prompt: >-
    Open the serial monitor at 115200 baud. The board wakes every 5 seconds
    and says the timer woke it. Press the button while it sleeps, and it
    wakes at once and says the button woke it.
quiz:
  - question: The board wakes from deep sleep. Where does the sketch carry on from?
    choices:
      - The line after esp_deep_sleep_start()
      - The top of setup(), as after a reset
      - The top of loop()
    answer: 1
    why: Deep sleep turns the processor and its RAM off. Waking is a fresh start, so setup() runs again, and only RTC memory remembers anything.
  - question: Why is bootCount marked RTC_DATA_ATTR?
    choices:
      - So it is stored in flash for ever
      - So it lives in the RTC memory, which stays powered in deep sleep
      - So the timer can change it
    answer: 1
    why: The RTC memory is a small part of the chip that keeps its power in deep sleep. A plain variable is in the main RAM, which loses its contents.
  - question: A sensor is awake 2 s in every 600 s at 120 mA, and draws 0.01 mA asleep. About how long does a 2000 mAh battery last?
    choices: [About 17 hours, About 200 days, About 10 years]
    answer: 1
    why: The average is (2 x 120 + 598 x 0.01) / 600 = 0.41 mA, and 2000 mAh / 0.41 mA = 4880 hours, about 203 days.
---

## Learn

An ESP32 running flat out with Wi-Fi on draws around 100 mA, which empties a battery in a day or two. Most sensors only need to be awake for a moment: read, send, done. **Deep sleep** turns nearly the whole chip off between those moments. The processors, the radio and the main RAM all lose power, and only a small corner of the chip stays on, the **RTC** (real-time clock) part, with its timer, a few pins and 8 KB of memory. In deep sleep the chip draws about 10 microamps (uA), ten thousand times less than with Wi-Fi.

`esp_deep_sleep_start()` goes to sleep. Before that, the sketch says what may wake it, its **wake sources**:

- **The timer:** `esp_sleep_enable_timer_wakeup(us)` wakes it after that many microseconds.
- **One pin:** `esp_sleep_enable_ext0_wakeup(GPIO_NUM_33, 0)` wakes it when IO33 goes low, here when the button is pressed. Only the RTC pins can do this: GPIO 0, 2, 4, 12 to 15, 25 to 27 and 32 to 39.
- **Touch:** a finger on a touch pin, as exercise 2 shows. Several pins at once can wake it too.

Waking is not like coming back from `delay()`. The main RAM was off, so the sketch starts again from the top of `setup()`, as after a reset. `esp_sleep_get_wakeup_cause()` says what woke it. A variable marked `RTC_DATA_ATTR` lives in the RTC memory and keeps its value from one wake to the next, so `bootCount` counts up. It starts at 0 only when the power first comes on.

In deep sleep the normal pull-ups are off. `rtc_gpio_pullup_en` turns on the RTC part's own pull-up on IO33, so the open button still reads high while the board sleeps.

### Good practice

- Work out a power budget before you pick a battery: each current times the time it lasts, added up over one cycle, over the cycle's length, gives the average.
- Stay awake as briefly as you can, and do the slow part (joining Wi-Fi) only when there is something to send.
- Measure the whole board asleep with the meter before you trust the budget. A development board's regulator, USB chip and power LED draw milliamps, far more than the chip.
- A lithium cell is a protected cell, on its own charger, never shorted, crushed or punctured.
- Never charge a lithium cell below freezing or leave it charging unattended, and store it part charged, about half full.

### The deeper idea

The budget for a weather sensor that wakes every 10 minutes and stays awake 2 seconds with Wi-Fi on goes like this. With Wi-Fi on, the ESP32 takes 95 to 100 mA while it listens and up to about 240 mA in short bursts while it sends, so take 120 mA on average while awake. Asleep it takes 0.01 mA. One cycle is 600 seconds:

- awake: 2 s x 120 mA = 240 mA s
- asleep: 598 s x 0.01 mA = 6 mA s
- average: (240 + 6) / 600 = 0.41 mA
- a 2000 mAh battery: 2000 / 0.41 = 4880 hours, about 203 days

### Scene: deep-sleep (awake_ms: 2000, sleep_s: 598, awake_ma: 120, sleep_ua: 10, battery_mah: 2000)

The tall block is the 2 s awake, the long flat line the 598 s asleep. Slide the sleep shorter and watch the average climb and the battery life fall.

That is for the bare ESP32. A DevKitC board asleep still powers its 3.3 V regulator, which alone takes about 5 mA, plus the USB chip and the power LED. The asleep line becomes 598 s x 5 mA = 2990 mA s, the average (240 + 2990) / 600 = 5.4 mA, and the battery lasts 2000 / 5.4 = 370 hours, about 15 and a half days.

### Scene: deep-sleep (awake_ms: 2000, sleep_s: 598, awake_ma: 120, sleep_ua: 5000, battery_mah: 2000)

The same cycle with the DevKitC's 5 mA asleep. The sleep was the same, and the board threw the savings away. A battery build uses a bare module or a board made for low power, with a regulator that takes a few microamps. Plan on less than the sum too, as the regulator wastes some and a cell loses some charge on its own.

A lithium polymer cell (LiPo) gives 4.2 V when full and about 3.7 V most of the way down, and is flat at about 3.0 V. The ESP32 needs 3.3 V, so the cell feeds it through a regulator that still works with only a little more in than out (a low-dropout regulator). A protected cell has a small circuit that cuts it off when it is shorted or run too flat.

## Wire

- IO33 -> one leg of the button. The button's other leg -> GND.
- IO23 -> 220 Ohm resistor -> green LED long leg. LED short leg -> GND.

IO33 is an RTC pin, so it can wake the board, and it is not a strapping pin. The green LED lights only while the board is awake, about 0.2 s in every 5 s, so you can see the board sleep. It takes (3.3 V - 1.9 V) / (220 + 33 Ohm) = 5.5 mA while it is on.

## Code

```cpp
RTC_DATA_ATTR int bootCount = 0;
```

Lives in the RTC memory, so it keeps counting across sleeps. The `= 0` happens only at power-on.

```cpp
Serial.printf("Boot %d: woke by %s\n", bootCount,
              wakeWords(esp_sleep_get_wakeup_cause()));
```

`wakeWords()` turns the wake cause into words. After the power first comes on the cause is "undefined", which it reports as power on.

```cpp
while (digitalRead(BUTTON_PIN) == LOW) {
  delay(10);
}
```

A button wake is a level, not an edge: a button still held when the board goes back to sleep wakes it again straight away. So the sketch waits for the button to come up first.

```cpp
esp_sleep_enable_ext0_wakeup(BUTTON_GPIO, 0);
esp_sleep_enable_timer_wakeup(SLEEP_SECONDS * US_PER_SECOND);
esp_deep_sleep_start();
```

Two wake sources, the button going low and 5 seconds passing, and whichever comes first wakes it. `Serial.flush()` just before makes sure the last line has gone out of the serial port before the chip stops.

## Simulate

Run it. The green LED flashes every 5 seconds and the serial monitor counts the boots, each woken by the timer. Press the button while the board sleeps and it wakes at once, woken by the button. Take out the loop that waits for the button to come up, and hold the button down: the board wakes over and over while it is held, as the real one does.

### Scene: timing (pins: IO23, from_ms: 0, to_ms: 8000)

The check's run: IO23 lights for 0.2 s on each wake, at power-on and again about 5 s later when the timer wakes it. The check presses the button at 7 s, and the third flash comes at once, with no wait for the timer.

The simulator does not model the current, so the budget is worked out by hand. It runs your code, not the real chip, and its timing is approximate: its `millis()` goes on counting through a sleep, where the real chip starts again from about 0 on each wake, so the sketch does not print it. The check waits through one timer wake, presses the button at 7 s, and reads the serial port for the power-on, timer and button lines.

## Build

Wire it, flash the lesson and open the serial monitor at 115200 baud.

- Uploading needs the board awake. If an upload will not start while it sleeps, hold BOOT, press and let go of EN, let go of BOOT, then upload.
- On some computers the serial monitor drops the port while the board sleeps and does not catch the first line after a wake. Open it again, or make the sleep longer.
- If the button never wakes it, check it is on IO33, an RTC pin.

To see the budget for real, power the board from a 5 V supply through the meter on its mA range, wired into the 5V pin rather than through USB. Read it awake and asleep. A DevKitC asleep reads milliamps, not microamps, which is the regulator and the LED.

## Try it

Three changes. The first keeps a count of its own, the second adds a wake source, and the third has the sketch work out its own battery budget.

## Done

You put the ESP32 into deep sleep and woke it with a timer and a button, kept a count in RTC memory, and worked out a battery budget with the datasheet's currents, which showed that the board around the chip matters as much as the chip. Next, preferences in flash, which keep a setting even when the power goes off.
