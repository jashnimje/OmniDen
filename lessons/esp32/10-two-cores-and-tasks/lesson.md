---
id: esp32-10
track: esp32
number: 10
title: Two cores and tasks
plan: 29
board: esp32
goal: Run a blink and a button as two FreeRTOS tasks on the two cores, pass each press to loop() through a queue, share the serial port with a mutex, and know what the task watchdog does.
parts:
  - {name: Push button, kind: button}
  - {name: Red LED, kind: led}
  - {name: 220 Ohm resistor, kind: resistor}
datasheet: ESP32 Technical Reference Manual, the "System and Memory" chapter on the two CPUs, then the chip maker's programming guide, the FreeRTOS pages on tasks and queues and the page on the task watchdog.
check:
  kind: serial
  run_ms: 2500
  steps:
    - {at_ms: 800, press: btn}
    - {at_ms: 1000, release: btn}
    - {at_ms: 1600, press: btn}
    - {at_ms: 1800, release: btn}
  lines: ["Blink task on core 0", "Button task on core 1", "Press 1", "Press 2"]
  prompt: >-
    Open the serial monitor at 115200 baud. The LED blinks twice a second
    the whole time, and each press of the button prints Press 1, Press 2
    without the blink missing a beat.
quiz:
  - question: A task's loop reads a sensor and never calls vTaskDelay or anything else that waits. What happens on the real board?
    choices:
      - Nothing, the task just runs faster
      - The other tasks on that core never get a turn, and the task watchdog restarts the chip after about 5 seconds
      - The task moves to the other core by itself
    answer: 1
    why: A task gives the core away only when it waits. One that never waits starves the idle task on its core, and the watchdog sees the idle task stop and restarts the chip.
  - question: The button task finds a press. Why does it put it in a queue rather than print it itself?
    choices:
      - A task cannot print
      - The queue hands the press to loop() safely, in order, and the button task goes straight back to watching the button
      - Queues are faster than Serial
    answer: 1
    why: The queue is a safe hand-over between tasks. The button task never waits on the slow serial port, and loop() gets every press in the order they came, up to eight waiting.
  - question: Two tasks call Serial.println at the same moment without the mutex. What can you see?
    choices:
      - Both lines, always whole
      - Letters from the two lines mixed together
      - Neither line
    answer: 1
    why: Each print is many small steps, and the other task can get a turn in the middle. Taking the mutex first means only one task prints at a time.
---

## Learn

On the Uno, `loop()` does everything in turn: lesson 08 kept two jobs going by checking `millis()` and never waiting. The ESP32 has a small operating system inside, **FreeRTOS**, that does that juggling for you. Each job is a **task**: a function with its own loop that never ends, and FreeRTOS switches between the tasks many times a second. `loop()` itself is one of them.

The ESP32 also has two **cores**, two processors on one chip. Core 0 runs the Wi-Fi and Bluetooth radio's own tasks, and core 1 runs `loop()`. `xTaskCreatePinnedToCore` starts a task and says which core it runs on. Here the blink task goes on core 0 and the button task on core 1.

A task gives its core away only when it waits. `vTaskDelay(pdMS_TO_TICKS(250))` means "I have nothing to do for 250 ms, let the others run". `pdMS_TO_TICKS` turns milliseconds into the system's **ticks**, which are 1 ms each on the ESP32. Unlike `delay()` on the Uno, waiting like this wastes nothing: the core does the other tasks' work meanwhile. When two tasks are ready at once, the one with the higher **priority** number goes first, so the button task gets priority 2 to answer quickly.

### Scene: cores (tasks: blink button)

Each block is a task running. Core 0 shares its time between the Wi-Fi radio and the blink task, and core 1 between `loop()` and the button task. Each block ends where its task waits, and the gaps are the core with nothing to do.

Tasks must not grab the same thing at the same time. Two tools keep them apart:

- A **queue** hands values from one task to another, in order. The button task puts each press in the queue and goes straight back to watching, and `loop()` takes them out when it is ready. `xQueueReceive` waits up to the time given for something to arrive.
- A **mutex** (short for mutual exclusion) is a token only one task can hold. `say()` takes it before printing and gives it back after, so two tasks' lines never mix.

### Good practice

- Every task's loop waits somewhere, with `vTaskDelay`, a queue or a mutex, so the other tasks on its core get their turn.
- Give each task a job of its own, and pass values between tasks through a queue, not a shared variable both change.
- Wrap anything two tasks share, such as the serial port or the I2C bus, in a mutex.
- Turn the watchdog on for a sketch that must never hang, such as an alarm or a heater: it restarts the board when a task stops coming round, and the start-up line from lesson 1 then says why.

### The deeper idea

The **task watchdog** is a timer that every task it watches must reset, a "still alive" call, within a few seconds. A task stuck in a loop that never waits misses the reset, and the watchdog restarts the chip. The ESP32's core software already watches the idle task on each core, which only runs when every other task waits, with a 5 second timeout. A task that never waits starves it, and the board restarts. Afterwards `esp_reset_reason()` reports a task watchdog.

The simulator does not model the watchdog, so this lesson's sketch leaves it out. On the real board, a task joins it like this:

```cpp
#include <esp_task_wdt.h>

void setup() {
  esp_task_wdt_config_t watchdog = {.timeout_ms = 5000, .idle_core_mask = 0, .trigger_panic = true};
  esp_task_wdt_reconfigure(&watchdog);
  esp_task_wdt_add(NULL);   // watch the task that calls this, here loop()
}

void loop() {
  esp_task_wdt_reset();     // still alive
  // ... the work, which must come round within 5 seconds
}
```

Reset it once per pass of the work, never from a second task that keeps going while the first one hangs, or the watchdog guards nothing.

Each task has its own **stack**, the memory for its local variables and calls, given in bytes when it starts: 4096 here. Too small and the task crashes when it calls something deep. `uxTaskGetStackHighWaterMark(NULL)` says how much a task never touched.

## Wire

- IO33 -> one leg of the button. The button's other leg -> GND.
- IO23 -> 220 Ohm resistor -> LED long leg. LED short leg -> GND.

IO33 has a pull-up inside, unlike GPIO 34 to 39, so `INPUT_PULLUP` holds it at 3.3 V while the button is open and the button reads LOW when pressed, as on the Uno. The LED takes about 5.7 mA, as in lesson 1.

## Code

```cpp
xTaskCreatePinnedToCore(blinkTask, "blink", STACK_BYTES, NULL, 1, NULL, 0);
```

Starts `blinkTask` as a task: its name for debugging, 4096 bytes of stack, nothing passed in, priority 1, no handle kept, on core 0.

```cpp
for (;;) {
  on = !on;
  digitalWrite(LED_PIN, on ? HIGH : LOW);
  vTaskDelay(pdMS_TO_TICKS(BLINK_MS));
}
```

A task's loop never ends: `for (;;)` runs for ever. The `vTaskDelay` is what lets the other tasks run.

```cpp
if (stable == LOW) {
  count++;
  xQueueSend(presses, &count, 0);
}
```

The button task debounces the press as lesson 07 did, with `xTaskGetTickCount()` in place of `millis()`, and puts the count in the queue. The `0` means "do not wait if the queue is full".

```cpp
if (xQueueReceive(presses, &count, pdMS_TO_TICKS(1000)) == pdTRUE) {
```

`loop()` waits up to a second for a press, giving its core away meanwhile, and prints it when one arrives.

```cpp
xSemaphoreTake(serialLock, portMAX_DELAY);
Serial.println(text);
xSemaphoreGive(serialLock);
```

`portMAX_DELAY` waits as long as it takes for the mutex. Every task that prints goes through `say()`.

## Simulate

Run it. The serial monitor says which core each task runs on, and the LED blinks twice a second. Press the button: `Press 1` appears and the blink does not miss a beat. Change `BLINK_MS` to 100 and the blink speeds up while the presses still come through, because each task waits on its own.

### Scene: timing (pins: IO23 IO33, from_ms: 0, to_ms: 2500)

The check's run: IO33 goes low for each press, at 0.8 s and 1.6 s, and IO23 keeps switching every 250 ms straight through both.

The simulator runs the tasks taking turns on one interpreter, not on two real cores, so the timing is simulated. A task only hands over when it waits, so a task that never waits stops the whole simulation, where on the real board it would stop its own core and the watchdog would restart the chip. The simulator does not model the watchdog: try that part on the real board. The check presses the button twice and reads the serial port for both start-up lines and `Press 1` and `Press 2`.

## Build

Wire it, flash the lesson and open the serial monitor at 115200 baud. Press the button a few times while watching the LED.

- If one press prints two counts, the debounce time is too short for your button: try 80 ms.
- If the board restarts and prints `task_wdt` with a task's name, that task loops without waiting. Find its loop and add a `vTaskDelay`.
- If it restarts with a stack error naming a task, give that task a bigger stack, such as 8192 bytes.

Then try the watchdog for real: add the lines from The deeper idea, and add `while (true) {}` inside `loop()`. The board restarts about 5 seconds later, and the start-up line says why.

## Try it

Two changes to the tasks. The first passes a setting from `loop()` to the blink task, and the second adds a task of your own.

## Done

You ran jobs as FreeRTOS tasks on the two cores, handed presses from one task to another through a queue, and kept the serial port to one task at a time with a mutex. Every task waits somewhere, and the watchdog restarts the board when one stops coming round. Next, deep sleep: the board turns itself almost off between jobs and runs for months on a battery.
