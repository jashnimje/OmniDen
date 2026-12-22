import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_interp/testing.dart';
import 'package:test/test.dart';

/// Runs [src] on [board] for [ms] of simulated time and returns what it
/// printed.
String _run(
  String src, {
  Board? board,
  int ms = 1000,
  FakeHal? hal,
  void Function(SketchRun run)? check,
}) {
  board ??= Board.esp32;
  final h = hal ?? FakeHal();
  final run = Sketch.compile(src, board: board).start(h);
  run.runFor(Duration(milliseconds: ms));
  expect(run.error, isNull, reason: run.error?.describe);
  check?.call(run);
  return h.serialText;
}

void main() {
  group('FreeRTOS tasks on the ESP32', () {
    test('a task pinned to core 0 and loop on core 1 both run', () {
      final out = _run('''
TaskHandle_t worker = NULL;
volatile int ticks = 0;
void work(void *p) {
  for (;;) {
    ticks++;
    Serial.printf("work on %d\\n", xPortGetCoreID());
    vTaskDelay(pdMS_TO_TICKS(100));
  }
}
void setup() {
  Serial.begin(115200);
  xTaskCreatePinnedToCore(work, "work", 4096, NULL, 1, &worker, 0);
  Serial.println(worker != NULL ? "made" : "none");
}
void loop() {
  Serial.printf("loop on %d\\n", xPortGetCoreID());
  delay(250);
}
''', ms: 520);
      expect(out, startsWith('made\n'));
      expect('work on 0'.allMatches(out).length, 6);
      expect('loop on 1'.allMatches(out).length, 3);
    }, timeout: const Timeout(Duration(seconds: 30)));

    test('a task that never waits is switched out at the tick, so loop '
        'still runs', () {
      final out = _run('''
volatile unsigned long spins = 0;
void busy(void *p) { for (;;) { spins++; } }
void setup() {
  Serial.begin(115200);
  xTaskCreatePinnedToCore(busy, "busy", 2048, NULL, 1, NULL, 1);
}
void loop() {
  Serial.println(spins > 0 ? "spinning" : "not yet");
  delay(100);
}
''', ms: 350);
      expect(
        out.split('\n').where((l) => l == 'spinning').length,
        greaterThanOrEqualTo(3),
      );
    });

    test('the parameter reaches the task, and vTaskDelete(NULL) ends it', () {
      final out = _run('''
int value = 7;
void once(void *p) {
  Serial.println(*(int *)p);
  Serial.println(pcTaskGetName(NULL));
  vTaskDelete(NULL);
}
void setup() {
  Serial.begin(115200);
  xTaskCreate(once, "once", 2048, &value, 2, NULL);
}
void loop() { delay(1000); }
''', ms: 50);
      expect(out, '7\nonce\n');
    });

    test('a task that returns stops the sketch with a plain message', () {
      final hal = FakeHal();
      final run = Sketch.compile('''
void bad(void *p) { }
void setup() { xTaskCreate(bad, "bad", 2048, NULL, 1, NULL); }
void loop() { delay(10); }
''', board: Board.esp32).start(hal);
      run.runFor(const Duration(milliseconds: 20));
      expect(run.error?.message, contains('returned from its function'));
    });

    test('a queue carries values between tasks, and receive waits for one', () {
      final out = _run('''
QueueHandle_t q;
void producer(void *p) {
  int n = 0;
  for (;;) {
    n++;
    xQueueSend(q, &n, portMAX_DELAY);
    vTaskDelay(50);
  }
}
void setup() {
  Serial.begin(115200);
  q = xQueueCreate(4, sizeof(int));
  xTaskCreatePinnedToCore(producer, "p", 2048, NULL, 1, NULL, 0);
}
void loop() {
  int got;
  if (xQueueReceive(q, &got, pdMS_TO_TICKS(1000)) == pdTRUE) {
    Serial.printf("got %d at %lu\\n", got, millis());
  }
}
''', ms: 160);
      expect(out, contains('got 1 at 0'));
      expect(out, contains('got 2 at 50'));
      expect(out, contains('got 3 at 100'));
      expect(out, contains('got 4 at 150'));
    });

    test('a receive with a timeout gives pdFALSE when nothing comes', () {
      final out = _run('''
QueueHandle_t q;
void setup() {
  Serial.begin(115200);
  q = xQueueCreate(2, sizeof(int));
  int v;
  unsigned long t = millis();
  BaseType_t r = xQueueReceive(q, &v, 100);
  Serial.printf("%d after %lu\\n", r, millis() - t);
  int a = 1, b = 2, c = 3;
  Serial.println(xQueueSend(q, &a, 0));
  Serial.println(xQueueSend(q, &b, 0));
  Serial.println(xQueueSend(q, &c, 0));
  Serial.println(uxQueueMessagesWaiting(q));
  Serial.println(uxQueueSpacesAvailable(q));
  xQueuePeek(q, &v, 0);
  Serial.println(v);
  xQueueSendToFront(q, &c, 0);
  xQueueReset(q);
  xQueueSendToFront(q, &c, 0);
  xQueueReceive(q, &v, 0);
  Serial.println(v);
  xQueueOverwrite(q, &b);
  Serial.println(uxQueueMessagesWaiting(q));
}
void loop() { delay(1000); }
''', ms: 200);
      expect(out, '0 after 100\n1\n1\n0\n2\n0\n1\n3\n1\n');
    });

    test('a queue of text copies the whole item', () {
      final out = _run('''
QueueHandle_t q;
void setup() {
  Serial.begin(115200);
  q = xQueueCreate(2, 8);
  char msg[8] = "hello";
  xQueueSend(q, msg, 0);
  msg[0] = 'j';
  char out[8];
  xQueueReceive(q, out, 0);
  Serial.println(out);
}
void loop() { delay(1000); }
''', ms: 10);
      expect(out, 'hello\n');
    });

    test(
      'a mutex lets one task in at a time, and only its holder gives it',
      () {
        final out = _run('''
SemaphoreHandle_t lock;
void other(void *p) {
  for (;;) {
    if (xSemaphoreTake(lock, portMAX_DELAY) == pdTRUE) {
      Serial.println("other in");
      vTaskDelay(30);
      xSemaphoreGive(lock);
    }
    vTaskDelay(5);
  }
}
void setup() {
  Serial.begin(115200);
  lock = xSemaphoreCreateMutex();
  xSemaphoreTake(lock, 0);
  xTaskCreatePinnedToCore(other, "other", 2048, NULL, 1, NULL, 0);
  delay(20);
  Serial.println("setup out");
  xSemaphoreGive(lock);
}
void loop() {
  Serial.println(xSemaphoreGive(lock));
  delay(1000);
}
''', ms: 30);
        // setup's own turn goes on into loop(), whose give fails: it is not the
        // holder any more.
        expect(out, 'setup out\n0\nother in\n');
      },
    );

    test('a binary semaphore given from an interrupt wakes a task', () {
      final hal = FakeHal();
      hal.setInputAt(10000, 4, true);
      final out = _run(
        '''
SemaphoreHandle_t sem;
void IRAM_ATTR onPin() {
  BaseType_t woken = pdFALSE;
  xSemaphoreGiveFromISR(sem, &woken);
  portYIELD_FROM_ISR(woken);
}
void waiter(void *p) {
  for (;;) {
    if (xSemaphoreTake(sem, portMAX_DELAY)) Serial.printf("edge at %lu\\n", millis());
  }
}
void setup() {
  Serial.begin(115200);
  sem = xSemaphoreCreateBinary();
  pinMode(4, INPUT);
  attachInterrupt(4, onPin, RISING);
  xTaskCreatePinnedToCore(waiter, "w", 2048, NULL, 2, NULL, 0);
  Serial.println(uxSemaphoreGetCount(sem));
}
void loop() { delay(5); }
''',
        hal: hal,
        ms: 30,
      );
      expect(out, '0\nedge at 10\n');
    });

    test('counting and recursive semaphores, and task notifications', () {
      final out = _run('''
SemaphoreHandle_t slots, rec;
TaskHandle_t sleeper;
void napper(void *p) {
  for (;;) {
    uint32_t n = ulTaskNotifyTake(pdTRUE, portMAX_DELAY);
    Serial.printf("notified %u at %lu\\n", n, millis());
  }
}
void setup() {
  Serial.begin(115200);
  slots = xSemaphoreCreateCounting(3, 2);
  Serial.println(uxSemaphoreGetCount(slots));
  xSemaphoreTake(slots, 0);
  xSemaphoreTake(slots, 0);
  Serial.println(xSemaphoreTake(slots, 0));
  rec = xSemaphoreCreateRecursiveMutex();
  xSemaphoreTakeRecursive(rec, 0);
  xSemaphoreTakeRecursive(rec, 0);
  Serial.println(xSemaphoreGiveRecursive(rec));
  Serial.println(xSemaphoreGiveRecursive(rec));
  Serial.println(xSemaphoreGiveRecursive(rec));
  xTaskCreatePinnedToCore(napper, "nap", 2048, NULL, 1, &sleeper, 0);
  Serial.println(ulTaskNotifyTake(pdTRUE, 0));
}
void loop() {
  delay(40);
  xTaskNotifyGive(sleeper);
  xTaskNotifyGive(sleeper);
}
''', ms: 50);
      expect(out, '2\n0\n1\n1\n0\n0\nnotified 2 at 40\n');
    });

    test('priority, suspend, resume, delay-until and the tick count', () {
      final out = _run('''
TaskHandle_t t;
volatile int runs = 0;
void counter(void *p) {
  TickType_t last = xTaskGetTickCount();
  for (;;) {
    runs++;
    vTaskDelayUntil(&last, 10);
  }
}
void setup() {
  Serial.begin(115200);
  xTaskCreatePinnedToCore(counter, "c", 3000, NULL, 3, &t, 0);
  Serial.println(uxTaskPriorityGet(t));
  vTaskPrioritySet(t, 4);
  Serial.println(uxTaskPriorityGet(t));
  Serial.println(uxTaskGetStackHighWaterMark(t));
  delay(55);
  vTaskSuspend(t);
  int seen = runs;
  delay(50);
  Serial.println(runs == seen ? "held" : "ran");
  vTaskResume(t);
  delay(50);
  Serial.println(runs > seen ? "resumed" : "stuck");
  Serial.println(xTaskGetTickCount());
  taskYIELD();
  vTaskDelay(0);
  Serial.println(xTaskGetCurrentTaskHandle() != t);
}
void loop() { delay(1000); }
''', ms: 200);
      expect(out, '3\n4\n2250\nheld\nresumed\n155\n1\n');
    });

    test('loop() can end itself, and the C3 has one core', () {
      final out = _run(
        '''
void worker(void *p) { for (;;) { Serial.printf("core %d\\n", xPortGetCoreID()); vTaskDelay(100); } }
void setup() {
  Serial.begin(115200);
  xTaskCreatePinnedToCore(worker, "w", 2048, NULL, 1, NULL, 1);
}
void loop() { Serial.println("loop once"); vTaskDelete(NULL); }
''',
        board: Board.esp32c3,
        ms: 150,
      );
      // On one core a new task of the same priority waits for loop's turn.
      expect(out, 'loop once\ncore 0\ncore 0\n');
    });

    test('a queue call on a NULL handle stops with a message', () {
      final hal = FakeHal();
      final run = Sketch.compile('''
QueueHandle_t q;
void setup() { int v = 1; xQueueSend(q, &v, 0); }
void loop() {}
''', board: Board.esp32).start(hal);
      run.runFor(const Duration(milliseconds: 5));
      expect(run.error?.message, contains('NULL or not a queue'));
    });
  });
}
