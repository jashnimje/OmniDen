// ESP32 lesson 10, exercise 1: the button sets the blink speed.
//
// Wiring:
//   IO33 -> button -> GND
//   IO23 -> 220 Ohm resistor -> LED long leg; LED short leg -> GND

const int LED_PIN = 23;
const int BUTTON_PIN = 33;
const int SLOW_MS = 250;
const int FAST_MS = 100;
const int BUTTON_POLL_MS = 10;
const int DEBOUNCE_MS = 50;
const int STACK_BYTES = 4096;
const int QUEUE_LENGTH = 8;

QueueHandle_t presses;
SemaphoreHandle_t serialLock;

// Written by loop(), read by the blink task. volatile makes each read
// fetch it again rather than keep an old copy.
volatile int blinkMs = SLOW_MS;

void say(const char *text) {
  xSemaphoreTake(serialLock, portMAX_DELAY);
  Serial.println(text);
  xSemaphoreGive(serialLock);
}

void blinkTask(void *unused) {
  bool on = false;
  for (;;) {
    on = !on;
    digitalWrite(LED_PIN, on ? HIGH : LOW);
    vTaskDelay(pdMS_TO_TICKS(blinkMs));
  }
}

void buttonTask(void *unused) {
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

void setup() {
  Serial.begin(115200);
  pinMode(LED_PIN, OUTPUT);
  pinMode(BUTTON_PIN, INPUT_PULLUP);
  presses = xQueueCreate(QUEUE_LENGTH, sizeof(int));
  serialLock = xSemaphoreCreateMutex();
  xTaskCreatePinnedToCore(blinkTask, "blink", STACK_BYTES, NULL, 1, NULL, 0);
  xTaskCreatePinnedToCore(buttonTask, "button", STACK_BYTES, NULL, 2, NULL, 1);
}

void loop() {
  int count;
  if (xQueueReceive(presses, &count, pdMS_TO_TICKS(1000)) == pdTRUE) {
    blinkMs = blinkMs == SLOW_MS ? FAST_MS : SLOW_MS;
    char line[24];
    snprintf(line, sizeof line, "Press %d", count);
    say(line);
  }
}
