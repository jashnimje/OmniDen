import 'package:omniden_interp/omniden_interp.dart';
import 'package:omniden_interp/testing.dart';
import 'package:test/test.dart';

String _run(
  String body, {
  Board? board,
  FakeHal? hal,
  int ms = 100,
  String globals = '',
  Map<String, Object?>? retained,
  void Function(SketchRun run)? check,
}) {
  board ??= Board.esp32;
  final h = hal ?? FakeHal();
  final run = Sketch.compile(
    '$globals\nvoid setup() {\n  Serial.begin(115200);\n$body\n}\nvoid loop() { delay(1000); }\n',
    board: board,
  ).start(h, retained: retained);
  run.runFor(Duration(milliseconds: ms));
  expect(run.error, isNull, reason: run.error?.describe);
  check?.call(run);
  return h.serialText;
}

SketchError _compileError(String body, Board board) {
  try {
    Sketch.compile('void setup() {\n$body\n}\nvoid loop() {}\n', board: board);
  } on SketchError catch (e) {
    return e;
  }
  fail('it compiled');
}

void main() {
  group('the boards', () {
    test('every simulator board has an interpreter board', () {
      for (final id in [
        'uno',
        'nano',
        'esp32',
        'esp32s3',
        'esp32c3',
        'esp8266',
        'd1_mini',
        'pico_w',
        'pico2_w',
      ]) {
        expect(Board.byId(id)?.id, id);
      }
      expect(Board.byId('mega'), isNull);
      // In catalogue order, by id.
      expect(
        [
          for (final b in Board.all)
            if (b.isEsp32Family) b.id,
        ],
        ['esp32', 'esp32c3', 'esp32s3'],
      );
      expect(Board.d1Mini.isEsp8266, isTrue);
      expect(Board.pico2W.isRp2, isTrue);
    });

    test('each defines its core macros and pin names', () {
      expect(
        _run('''
#if defined(CONFIG_IDF_TARGET_ESP32S3) && defined(ARDUINO_ARCH_ESP32)
  Serial.println("s3");
#endif
  Serial.println(LED_BUILTIN);
  Serial.println(A0);
  Serial.println(T14);
  Serial.println(SDA);
  Serial.println(F_CPU);''', board: Board.esp32s3),
        's3\n38\n1\n14\n8\n240000000\n',
      );
      expect(
        _run('''
#ifdef ARDUINO_ESP32C3_DEV
  Serial.println("c3");
#endif
  Serial.println(LED_BUILTIN);
  Serial.println(SCK);
  Serial.println(F_CPU);''', board: Board.esp32c3),
        'c3\n8\n4\n160000000\n',
      );
      expect(
        _run('''
#ifdef ARDUINO_ESP8266_WEMOS_D1MINI
  Serial.println("d1");
#endif
  Serial.println(D1);
  Serial.println(F_CPU);''', board: Board.d1Mini),
        'd1\n5\n80000000\n',
      );
      expect(
        _run('''
#if defined(PICO_RP2350) && defined(ARDUINO_ARCH_RP2040)
  Serial.println("pico 2");
#endif
  Serial.println(A0);''', board: Board.pico2W),
        'pico 2\n26\n',
      );
      expect(_run('Serial.println(T0); Serial.println(DAC2);'), '4\n26\n');
    });

    test('the facts the simulator reads', () {
      expect(Board.esp32.touchPins[9], 32);
      expect(Board.esp32c3.touchPins, isEmpty);
      expect(Board.esp32.dacPins, [25, 26]);
      expect(Board.esp32s3.dacPins, isEmpty);
      expect(Board.esp32c3.ledc, (6, 14));
      expect(Board.esp32.serialPinsOf(2), (4, 25));
      expect(Board.pico2W.serialPinsOf(1), (1, 0));
      expect(Board.uno.serialPinsOf(1), isNull);
      expect(Board.esp32c3.chipModel, 'ESP32-C3');
      expect(Board.uno.cpuMhz, 16);
    });
  });

  group('LEDC PWM', () {
    test('the 3.x API attaches a pin, writes, plays tones and detaches', () {
      final hal = FakeHal();
      final out = _run('''
  Serial.println(ledcAttach(4, 5000, 12));
  Serial.println(ledcAttach(4, 5000, 12));
  ledcWrite(4, 1024);
  Serial.println(ledcRead(4));
  Serial.println(ledcReadFreq(4));
  ledcWrite(4, 4095);
  Serial.println(ledcWriteTone(4, 440));
  Serial.println(ledcWriteNote(4, NOTE_A, 4));
  Serial.println(ledcWriteNote(4, NOTE_A, 9));
  Serial.println(ledcChangeFrequency(4, 1000, 8));
  Serial.println(ledcChangeFrequency(4, 1000000, 8));
  Serial.println(ledcWriteTone(4, 0));
  Serial.println(ledcAttachChannel(5, 1000, 8, 15));
  Serial.println(ledcWriteChannel(15, 128));
  Serial.println(ledcWriteChannel(14, 128));
  Serial.println(ledcDetach(4));
  Serial.println(ledcDetach(4));
  Serial.println(ledcWrite(4, 10));''', hal: hal);
      expect(
        out,
        '1\n0\n1024\n5000\n440\n440\n0\n1000\n0\n0\n1\n1\n0\n1\n0\n0\n',
      );
      expect(hal.ledc[4], (0, 8, 0));
      expect(hal.ledc[5], (1000, 8, 128));
    });

    test('the core refuses a resolution past the chip and a frequency the '
        'clock cannot reach', () {
      expect(
        _run('''
  Serial.println(ledcAttach(4, 1000, 21));
  Serial.println(ledcAttach(4, 1000, 20));
  Serial.println(ledcAttach(5, 40000000, 2));
  Serial.println(ledcAttach(5, 40000000, 1));'''),
        '0\n0\n0\n1\n',
      );
      expect(
        _run('Serial.println(ledcAttach(4, 1000, 15));', board: Board.esp32s3),
        '0\n',
      );
    });

    test('the C3 has six channels and four timers', () {
      expect(
        _run('''
  for (int p = 0; p < 7; p++) Serial.print(ledcAttach(p, 1000, 8));
  Serial.println();''', board: Board.esp32c3),
        '1111110\n',
      );
      expect(
        _run('''
  for (int p = 0; p < 5; p++) Serial.print(ledcAttach(p, 1000 + p, 8));
  Serial.println();''', board: Board.esp32c3),
        '11110\n',
      );
    });

    test(
      'the 2.x channel API: ledcSetup, ledcAttachPin, ledcWrite(channel)',
      () {
        final hal = FakeHal();
        final out = _run('''
  Serial.println(ledcSetup(2, 5000, 8));
  Serial.println(ledcSetup(20, 5000, 8));
  ledcAttachPin(18, 2);
  ledcAttachPin(19, 9);
  ledcWrite(2, 255);
  Serial.println(ledcRead(2));
  ledcSetup(2, 1000, 10);
  ledcDetachPin(18);''', hal: hal);
        expect(out, '5000\n0\n255\n');
        expect(hal.ledc[18], (0, 10, 0));
        expect(hal.ledc[19], isNull);
      },
    );

    test('analogWrite takes its frequency and resolution, per pin or for '
        'pins it attaches later', () {
      final hal = FakeHal();
      _run('''
  analogWriteFrequency(5000);
  analogWriteResolution(10);
  analogWrite(4, 512);
  analogWriteFrequency(4, 200);
  analogWriteResolution(4, 12);
  analogWriteFrequency(4, 1000000000);
  analogWriteResolution(4, 30);''', hal: hal);
      expect(hal.ledc[4], (200, 12, 512));
    });
  });

  group('the DAC, touch and the ADC', () {
    test('dacWrite drives only the ESP32\'s two DAC pins', () {
      final hal = FakeHal();
      _run(
        'dacWrite(25, 128); dacWrite(4, 50); dacWrite(26, 300); dacDisable(26); dacDisable(4);',
        hal: hal,
      );
      expect(hal.dac, {25: 128, 26: 44});
      expect(hal.modes[26], PinMode.input);
      expect(
        _compileError('dacWrite(25, 1);', Board.esp32s3).message,
        contains('dacWrite'),
      );
    });

    test('touchRead reads a touch pin and gives 0 on another', () {
      final hal = FakeHal()..touchValues[4] = 23;
      expect(
        _run(
          'Serial.println(touchRead(T0)); Serial.println(touchRead(5));',
          hal: hal,
        ),
        '23\n0\n',
      );
      expect(
        _compileError('touchRead(4);', Board.esp32c3).kind,
        SketchErrorKind.unknownName,
      );
    });

    test('a touch interrupt fires on the move into a touch: below the '
        'threshold on the ESP32, above it on the S3', () {
      final hal = FakeHal()..touchValues[4] = 60;
      hal.at(20000, () => hal.touchValues[4] = 10);
      hal.at(40000, () => hal.touchValues[4] = 60);
      hal.at(60000, () => hal.touchValues[4] = 12);
      final out = _run(
        '''
  touchAttachInterrupt(T0, onTouch, 40);
  touchAttachInterrupt(5, onTouch, 40);
  delay(30);
  Serial.println(touchInterruptGetLastStatus(T0));
  delay(40);
  touchDetachInterrupt(T0);''',
        globals: 'volatile int touches = 0;\nvoid onTouch() { touches++; Serial.printf("touch %d\\n", touches); }',
        hal: hal,
        ms: 200,
      );
      expect(out, 'touch 1\n1\ntouch 2\n');
      final s3 = FakeHal()..touchValues[3] = 1000;
      s3.at(10000, () => s3.touchValues[3] = 5000);
      expect(
        _run(
          'touchAttachInterruptArg(3, onTouch, &seven, 3000); delay(30);',
          globals: 'int seven = 7;\nvoid onTouch(void *arg) { Serial.println(*(int *)arg); }',
          board: Board.esp32s3,
          hal: s3,
        ),
        '7\n',
      );
    });

    test('attenuation and millivolts go to the HAL', () {
      final hal = FakeHal()..millivolts[34] = 1234;
      expect(
        _run('''
  analogSetAttenuation(ADC_6db);
  analogSetPinAttenuation(34, ADC_11db);
  analogSetClockDiv(1);
  Serial.println(adcAttachPin(34));
  Serial.println(analogReadMilliVolts(34));
  analogSetWidth(10);
  Serial.println(analogRead(34));''', hal: hal..analogValues[34] = 4095),
        '1\n1234\n1023\n',
      );
      expect(hal.attenuation, {-1: 2, 34: 3});
    });
  });

  group('sleep and restart', () {
    test('deep sleep hands the HAL its wake sources and never comes back', () {
      final hal = FakeHal();
      final out = _run(
        '''
  esp_sleep_enable_timer_wakeup(5 * 1000000ULL);
  esp_sleep_enable_ext0_wakeup(GPIO_NUM_33, 1);
  esp_sleep_enable_ext1_wakeup(0x300000000ULL, ESP_EXT1_WAKEUP_ANY_HIGH);
  touchSleepWakeUpEnable(T3, 40);
  esp_sleep_enable_touchpad_wakeup();
  Serial.println("sleeping");
  esp_deep_sleep_start();
  Serial.println("never");''',
        hal: hal,
        ms: 10000,
      );
      expect(out, 'sleeping\n');
      final w = hal.sleeps.single;
      expect(w.timerUs, 5000000);
      expect(w.ext0Pin, 33);
      expect(w.ext0Level, isTrue);
      expect(w.ext1Mask, 0x300000000);
      expect(w.ext1AnyHigh, isTrue);
      expect(w.touchPins, {15: 40});
      expect(w.never, isFalse);
    });

    test('RTC memory survives into the next run, and the wake cause is the '
        'HAL\'s', () {
      const globals = 'RTC_DATA_ATTR int boots = 0;\nint plain = 0;';
      const body = '''
  boots++;
  plain++;
  Serial.printf("boot %d plain %d cause %d\\n", boots, plain, esp_sleep_get_wakeup_cause());
  Serial.println(esp_reset_reason() == ESP_RST_DEEPSLEEP ? "from sleep" : "power on");
  esp_deep_sleep(1000);''';
      Map<String, Object?>? kept;
      final first = _run(
        body,
        globals: globals,
        check: (r) => kept = r.retained,
      );
      expect(first, 'boot 1 plain 1 cause 0\npower on\n');
      expect(kept, {'boots': 1});
      final hal = FakeHal()..wakeCause = WakeCause.timer;
      final second = _run(body, globals: globals, hal: hal, retained: kept);
      expect(second, 'boot 2 plain 1 cause 4\nfrom sleep\n');
      expect(hal.sleeps.single.timerUs, 1000);
    });

    test('light sleep carries on once its timer or its pin wakes it', () {
      final hal = FakeHal();
      hal.setInputAt(60000, 33, true);
      final out = _run(
        '''
  esp_sleep_enable_timer_wakeup(20000);
  unsigned long t = millis();
  esp_light_sleep_start();
  Serial.printf("%lu cause %d\\n", millis() - t, esp_sleep_get_wakeup_cause());
  esp_sleep_disable_wakeup_source(ESP_SLEEP_WAKEUP_TIMER);
  esp_sleep_enable_ext0_wakeup(GPIO_NUM_33, 1);
  esp_light_sleep_start();
  Serial.printf("%lu cause %d\\n", millis() - t, esp_sleep_get_wakeup_cause());
  esp_sleep_disable_wakeup_source(ESP_SLEEP_WAKEUP_EXT0);
  esp_sleep_enable_ext1_wakeup(1ULL << 33, ESP_EXT1_WAKEUP_ANY_HIGH);
  esp_light_sleep_start();
  Serial.printf("cause %d status %llx\\n", esp_sleep_get_wakeup_cause(), esp_sleep_get_ext1_wakeup_status());''',
        hal: hal,
        ms: 200,
      );
      expect(out, '20 cause 4\n60 cause 2\ncause 3 status 200000000\n');
    });

    test(
      'light sleep with no source sleeps for good, and a touch wakes it',
      () {
        expect(
          _run(
            'esp_sleep_disable_wakeup_source(ESP_SLEEP_WAKEUP_ALL); esp_light_sleep_start(); Serial.println("woke");',
          ),
          '',
        );
        final hal = FakeHal()..touchValues[4] = 60;
        hal.at(15000, () => hal.touchValues[4] = 5);
        expect(
          _run(
            'touchSleepWakeUpEnable(T0, 30); esp_sleep_enable_touchpad_wakeup(); esp_light_sleep_start(); Serial.println(esp_sleep_get_wakeup_cause());',
            hal: hal,
          ),
          '5\n',
        );
      },
    );

    test('ESP.restart and the ESP8266\'s deep sleep go to the HAL', () {
      final hal = FakeHal();
      expect(_run('ESP.restart(); Serial.println("after");', hal: hal), '');
      expect(hal.restarts, 1);
      final e = FakeHal();
      expect(
        _run(
          'ESP.deepSleep(0); Serial.println("after");',
          board: Board.esp8266,
          hal: e,
        ),
        '',
      );
      expect(e.sleeps.single.timerUs, isNull);
      final r = FakeHal();
      _run('ESP.reset();', board: Board.d1Mini, hal: r);
      expect(r.restarts, 1);
      final s = FakeHal();
      _run('ESP.deepSleep(3000000);', hal: s);
      expect(s.sleeps.single.timerUs, 3000000);
    });

    test('the C3 has no ext0 wake', () {
      expect(
        _compileError(
          'esp_sleep_enable_ext0_wakeup(GPIO_NUM_2, 1);',
          Board.esp32c3,
        ).message,
        contains('no ext0'),
      );
    });

    test('the calls a sketch makes around sleep do nothing harmful', () {
      expect(
        _run('''
  Serial.println(gpio_hold_en(GPIO_NUM_4));
  gpio_hold_dis(GPIO_NUM_4);
  gpio_deep_sleep_hold_en();
  gpio_deep_sleep_hold_dis();
  rtc_gpio_pullup_en(GPIO_NUM_33);
  rtc_gpio_pullup_dis(GPIO_NUM_33);
  rtc_gpio_pulldown_en(GPIO_NUM_33);
  rtc_gpio_pulldown_dis(GPIO_NUM_33);
  rtc_gpio_isolate(GPIO_NUM_12);
  esp_sleep_pd_config(0, 0);
  esp_deep_sleep_enable_gpio_wakeup(4, ESP_GPIO_WAKEUP_GPIO_HIGH);
  uint32_t a = esp_random(), b = esp_random();
  Serial.println(a != b);'''),
        '0\n1\n',
      );
    });
  });

  group('the ESP object', () {
    test('on the ESP32 family', () {
      expect(
        _run('''
  Serial.println(ESP.getChipModel());
  Serial.println(ESP.getChipCores());
  Serial.println(ESP.getChipRevision());
  Serial.println(ESP.getCpuFreqMHz());
  Serial.println(ESP.getFreeHeap() > 100000);
  Serial.println(ESP.getHeapSize() > ESP.getMinFreeHeap());
  Serial.println(ESP.getMaxAllocHeap() > 0);
  Serial.println(ESP.getPsramSize());
  Serial.println(ESP.getFreePsram());
  Serial.println(ESP.getFlashChipSize());
  Serial.println(ESP.getFlashChipSpeed());
  Serial.println(ESP.getSketchSize() < ESP.getFreeSketchSpace());
  Serial.println(ESP.getSdkVersion());
  Serial.println((uint32_t)(ESP.getEfuseMac() & 0xFFFFFF), HEX);
  delay(10);
  Serial.println(ESP.getCycleCount() > 0);''', board: Board.esp32c3),
        'ESP32-C3\n1\n3\n160\n1\n1\n1\n0\n0\n4194304\n80000000\n1\nv5.5\n286F24\n1\n',
      );
    });

    test('on the ESP8266', () {
      final hal = FakeHal()..wakeCause = WakeCause.timer;
      expect(
        _run(
          '''
  Serial.println(ESP.getChipId(), HEX);
  Serial.println(ESP.getResetReason());
  Serial.println(ESP.getCpuFreqMHz());
  Serial.println(ESP.deepSleepMax() > 0);''',
          board: Board.esp8266,
          hal: hal,
        ),
        'CCBBAA\nDeep-Sleep Wake\n80\n1\n',
      );
      expect(
        _run('Serial.println(ESP.getResetReason());', board: Board.esp8266),
        'Power On\n',
      );
    });
  });

  group('serial pins', () {
    test('SoftwareSerial and moved hardware ports tell the HAL their pins', () {
      final hal = FakeHal();
      _run(
        '''
  link.begin(9600);
  Serial1.begin(9600);
  Serial2.begin(9600, SERIAL_8N1, 16, 17);''',
        globals: '#include <SoftwareSerial.h>\nSoftwareSerial link(12, 13);',
        hal: hal,
      );
      expect(hal.serialPinsOf, {10: (12, 13), 1: (26, 27), 2: (16, 17)});
    });

    test(
      'the Pico sets its pins before begin, and Serial on USB gives none',
      () {
        final hal = FakeHal();
        _run(
          '''
  Serial1.setTX(4);
  Serial1.setRX(5);
  Serial1.begin(115200);
  Serial2.setPins(9, 8);''',
          board: Board.picoW,
          hal: hal,
        );
        expect(hal.serialPinsOf, {1: (5, 4), 2: (9, 8)});
        final s3 = FakeHal();
        _run('Serial1.begin(9600);', board: Board.esp32s3, hal: s3);
        expect(s3.serialPinsOf, {1: (15, 16)});
        final uno = FakeHal();
        _run('Serial.println();', board: Board.uno, hal: uno);
        expect(uno.serialPinsOf, isEmpty);
      },
    );

    test('the C3 has no Serial2', () {
      expect(
        _compileError('Serial2.begin(9600);', Board.esp32c3).kind,
        SketchErrorKind.unknownName,
      );
    });
  });

  group('Preferences', () {
    const lib = '#include <Preferences.h>\nPreferences prefs;';

    test('each type round-trips, and survives into a new run', () {
      final nvs = NvStore();
      final out = _run(
        '''
  Serial.println(prefs.begin("app"));
  Serial.println(prefs.begin("again"));
  prefs.putChar("c", -5);
  prefs.putUChar("uc", 250);
  prefs.putShort("s", -300);
  prefs.putUShort("us", 60000);
  Serial.println(prefs.putInt("i", -70000));
  prefs.putUInt("ui", 4000000000UL);
  prefs.putLong("l", -2);
  prefs.putULong("ul", 3);
  Serial.println(prefs.putLong64("l64", -5000000000LL));
  prefs.putULong64("u64", 9000000000ULL);
  prefs.putBool("b", true);
  Serial.println(prefs.putFloat("f", 1.5));
  prefs.putDouble("d", 2.25);
  Serial.println(prefs.putString("str", "hello"));
  uint8_t raw[3] = {1, 2, 3};
  Serial.println(prefs.putBytes("blob", raw, 3));
  Serial.println(prefs.getChar("c"));
  Serial.println(prefs.getUChar("uc"));
  Serial.println(prefs.getShort("s"));
  Serial.println(prefs.getUShort("us"));
  Serial.println(prefs.getInt("i"));
  Serial.println(prefs.getUInt("ui"));
  Serial.println(prefs.getLong("l"));
  Serial.println(prefs.getULong("ul"));
  Serial.println((long)(prefs.getLong64("l64") / 1000));
  Serial.println((unsigned long)(prefs.getULong64("u64") / 1000));
  Serial.println(prefs.getBool("b"));
  Serial.println(prefs.getFloat("f"));
  Serial.println(prefs.getDouble("d"));
  Serial.println(prefs.getString("str"));
  Serial.println(prefs.getString("none", "dflt"));
  char buf[8];
  Serial.println(prefs.getString("str", buf, 8));
  Serial.println(buf);
  Serial.println(prefs.getString("str", buf, 3));
  Serial.println(prefs.getStringLength("str"));
  uint8_t back[3];
  Serial.println(prefs.getBytesLength("blob"));
  Serial.println(prefs.getBytes("blob", back, 3));
  Serial.println(back[2]);
  Serial.println(prefs.getBytes("blob", back, 2));
  prefs.end();''',
        globals: lib,
        hal: FakeHal(nvs: nvs),
      );
      expect(
        out,
        '1\n0\n4\n8\n4\n5\n3\n-5\n250\n-300\n60000\n-70000\n4000000000\n-2\n'
        '3\n-5000000\n9000000\n1\n1.50\n2.25\nhello\ndflt\n6\nhello\n0\n6\n3\n'
        '3\n3\n0\n',
      );
      expect(nvs.read('app', 'i')?.type, 'i32');
      final again = _run(
        '''
  prefs.begin("app", true);
  Serial.println(prefs.getInt("i", 1));
  Serial.println(prefs.putInt("i", 5));
  Serial.println(prefs.remove("i"));
  Serial.println(prefs.clear());''',
        globals: lib,
        hal: FakeHal(nvs: nvs),
      );
      expect(again, '-70000\n0\n0\n0\n');
    });

    test('a get of another type gives the default, and getType says what a '
        'key holds', () {
      final out = _run('''
  prefs.begin("t");
  prefs.putInt("n", 5);
  Serial.println(prefs.getUInt("n", 9));
  Serial.println(prefs.getShort("n", 8));
  Serial.println(prefs.getString("n", "x"));
  Serial.println(prefs.getFloat("n", 4.5));
  Serial.println(prefs.getBool("n", true));
  Serial.println(prefs.getType("n") == PT_I32);
  prefs.putString("s", "a");
  Serial.println(prefs.getType("s") == PT_STR);
  Serial.println(prefs.getType("none") == PT_INVALID);
  Serial.println(prefs.isKey("s"));
  Serial.println(prefs.remove("s"));
  Serial.println(prefs.isKey("s"));
  Serial.println(prefs.getBytesLength("n"));
  Serial.println(prefs.getStringLength("n"));
  uint8_t b[2];
  Serial.println(prefs.getBytes("n", b, 2));
  char c[2];
  Serial.println(prefs.getString("n", c, 2));
  Serial.println(prefs.freeEntries());
  Serial.println(prefs.clear());
  Serial.println(prefs.isKey("n"));''', globals: lib);
      expect(
        out,
        '9\n8\nx\n4.50\n1\n1\n1\n1\n1\n1\n0\n0\n0\n0\n0\n502\n1\n0\n',
      );
    });

    test('names over 15 characters and calls before begin are refused', () {
      final out = _run('''
  Serial.println(prefs.putInt("a", 1));
  Serial.println(prefs.getInt("a", 7));
  Serial.println(prefs.clear());
  Serial.println(prefs.begin("a-namespace-too-long"));
  Serial.println(prefs.begin(""));
  prefs.begin("ok");
  Serial.println(prefs.putInt("a-key-that-is-too-long", 1));
  Serial.println(prefs.getInt("a-key-that-is-too-long", 3));
  Serial.println(prefs.putBool("flag", false));
  Serial.println(prefs.getBool("flag", true));''', globals: lib);
      expect(out, '0\n7\n0\n0\n0\n0\n3\n1\n0\n');
    });

    test('Preferences is only on the ESP32 family', () {
      expect(
        () => Sketch.compile(
          '#include <Preferences.h>\nvoid setup() {}\nvoid loop() {}\n',
          board: Board.esp8266,
        ),
        throwsA(isA<SketchError>()),
      );
    });
  });
}
