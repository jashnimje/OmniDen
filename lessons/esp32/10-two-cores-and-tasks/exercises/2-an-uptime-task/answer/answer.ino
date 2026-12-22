// ESP32 lesson 10, exercise 2: a task that keeps time.
//
// Wiring:
//   IO33 -> button -> GND
//   IO23 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND
//
// Three jobs run side by side: a task blinks the LED, a task watches the
// button, and loop() reports each press. A queue carries the presses from
// the button task to loop(), and a mutex keeps two tasks from printing at
// once.

const int LED_PIN = 23;
const int BUTTON_PIN = 33;
const int BLINK_MS = 250;
const int BUTTON_POLL_MS = 10;
const int DEBOUNCE_MS = 50;
const int STACK_BYTES = 4096;
const int QUEUE_LENGTH = 8;

QueueHandle_t presses;
SemaphoreHandle_t serialLock;

// Only one task at a time may hold serialLock, so lines never mix.
void say(const char *text) {
  xSemaphoreTake(serialLock, portMAX_DELAY);
  Serial.println(text);
  xSemaphoreGive(serialLock);
}

void blinkTask(void *unused) {
  char line[40];
  snprintf(line, sizeof line, "Blink task on core %d", xPortGetCoreID());
  say(line);
  bool on = false;
  for (;;) {
    on = !on;
    digitalWrite(LED_PIN, on ? HIGH : LOW);
    // Gives the core to the other tasks until the time is up.
    vTaskDelay(pdMS_TO_TICKS(BLINK_MS));
  }
}

void buttonTask(void *unused) {
  char line[40];
  snprintf(line, sizeof line, "Button task on core %d", xPortGetCoreID());
  say(line);
  int stable = HIGH;
  int last = HIGH;
  TickType_t changedAt = xTaskGetTickCount();
  int count = 0;
  for (;;) {
    int reading = digitalRead(BUTTON_PIN);
    if (reading != last) {
      last = reading;
      changedAt = xTaskGetTickCount();
    }
    bool settled = xTaskGetTickCount() - changedAt >= pdMS_TO_TICKS(DEBOUNCE_MS);
    if (settled && reading != stable) {
      stable = reading;
      if (stable == LOW) {
        count++;
        xQueueSend(presses, &count, 0);
      }
    }
    vTaskDelay(pdMS_TO_TICKS(BUTTON_POLL_MS));
  }
}

void uptimeTask(void *unused) {
  TickType_t wokeAt = xTaskGetTickCount();
  int seconds = 0;
  for (;;) {
    // Wakes exactly a second after the last wake, so it never drifts.
    vTaskDelayUntil(&wokeAt, pdMS_TO_TICKS(1000));
    seconds++;
    char line[24];
    snprintf(line, sizeof line, "Uptime: %d s", seconds);
    say(line);
  }
}

void setup() {
  Serial.begin(115200);
  pinMode(LED_PIN, OUTPUT);
  pinMode(BUTTON_PIN, INPUT_PULLUP);
  presses = xQueueCreate(QUEUE_LENGTH, sizeof(int));
  serialLock = xSemaphoreCreateMutex();
  // name, stack, argument, priority, handle, core
  xTaskCreatePinnedToCore(blinkTask, "blink", STACK_BYTES, NULL, 1, NULL, 0);
  xTaskCreatePinnedToCore(buttonTask, "button", STACK_BYTES, NULL, 2, NULL, 1);
  xTaskCreatePinnedToCore(uptimeTask, "uptime", STACK_BYTES, NULL, 1, NULL, 0);
}

void loop() {
  int count;
  // Waits up to a second for a press, giving the core away meanwhile.
  if (xQueueReceive(presses, &count, pdMS_TO_TICKS(1000)) == pdTRUE) {
    char line[24];
    snprintf(line, sizeof line, "Press %d", count);
    say(line);
  }
}
