import 'package:omniden_engine/src/learn/lesson.dart';
import 'package:omniden_engine/src/learn/lesson_check.dart';
import 'package:omniden_engine/src/learn/scenes.dart';
import 'package:test/test.dart';

/// On a board the interpreter runs, `SPI.beginTransaction` clocks the
/// bytes as its SPISettings say, so the lesson's SPI trace shows the real
/// timing: the clock, the mode and the bit order.
void main() {
  const circuit = 'format: 1\nboard: esp32\nparts: []\nnets: []\n';
  const line = '### Scene: spi (byte: 1, from_ms: 0, to_ms: 500, board: esp32)';

  Map<String, Object?> trace(String settings) {
    final ask = lessonSceneTraceArgs(
      parseLessonSceneLine(line)!,
      board: 'esp32',
      circuit: circuit,
    )!;
    return traceLessonPins(
      const LessonCheck(kind: 'pin', runMs: 500, steps: []),
      circuit: circuit,
      source:
          '''
#include <SPI.h>
void setup() {
  SPI.begin();
  $settings
  digitalWrite(5, LOW);
  SPI.transfer(0xA5);
  digitalWrite(5, HIGH);
}
void loop() {}
''',
      pins: [for (final p in ask['pins'] as List) '$p'],
      fromMs: ask['from_ms'] as int? ?? 0,
      toMs: ask['to_ms'] as int? ?? 500,
      spi: ask['spi'] as int?,
    );
  }

  Map<String, Object?> byte(Map<String, Object?> t) =>
      (t['spi'] as List).single as Map<String, Object?>;

  test('SPISettings set the clock, the mode and the bit order of the '
      'byte the trace shows', () {
    final t = trace(
      'SPI.beginTransaction(SPISettings(4000000, LSBFIRST, SPI_MODE3));',
    );
    final b = byte(t);
    expect(b['mosi'], 0xA5);
    expect(b['bit_ns'], 250);
    expect(b['mode'], 3);
    expect(b['msb_first'], isFalse);
    final m = lessonSceneModel(
      parseLessonSceneLine(line)!,
      board: 'esp32',
      circuit: circuit,
      lessonTrace: t,
    );
    final clock = ((m['readouts'] as List).firstWhere(
      (r) => (r as Map)['label'] == 'Clock',
    ) as Map)['text'];
    expect(clock, '4 MHz, mode 3, lowest bit first');
    // Eight clock edges at 4 MHz: the byte takes 2 us on SCK.
    final sck = (t['pins'] as List).firstWhere(
      (p) => (p as Map)['pin'] == 'IO18',
    ) as Map;
    expect(sck['rising'], 8);
    // Mode 3 reads on the second edge, so each bit ends with the clock high.
    expect(((sck['levels'] as List).last as List)[1], 1);
  });

  // The clock idles high in modes 2 and 3, so the line is high when the
  // byte starts and each of its eight bits starts with a falling edge.
  for (final mode in [2, 3]) {
    test('in mode $mode the clock idles high before the first byte, so the '
        'trace has all eight leading edges', () {
      final t = trace(
        'SPI.beginTransaction(SPISettings(1000000, MSBFIRST, SPI_MODE$mode));',
      );
      final sck = (t['pins'] as List).firstWhere(
        (p) => (p as Map)['pin'] == 'IO18',
      ) as Map;
      final levels = [
        for (final l in sck['levels'] as List) ((l as List)[1] as num).toInt(),
      ];
      var falling = 0;
      for (var i = 1; i < levels.length; i++) {
        if (levels[i - 1] == 1 && levels[i] == 0) falling++;
      }
      expect(falling, 8, reason: 'levels $levels');
      expect(sck['rising'], 8);
      expect(levels.first, 1, reason: 'idle high when the byte starts');
      expect(levels.last, 1, reason: 'idle again after the byte');
      expect(byte(t)['mode'], mode);
    });
  }

  test('with no settings the bus stays at 1 MHz, mode 0, highest bit '
      'first', () {
    final b = byte(trace(''));
    expect(b['bit_ns'], 1000);
    expect(b['mode'], 0);
    expect(b['msb_first'], isTrue);
  });
}
