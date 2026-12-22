// Two board tables written into source as text, against the catalogue:
// the header GPIOs the sample checker allows (`_headerGpios`, private to
// packages/omniden_app/tool/samples.dart) and the pins the simulator's ADC2
// warning names (`_adc2Blocked` in packages/omniden_sim/lib/src/runner/
// board_hal.dart). Both are read, never edited, and the differences are
// listed with their reasons.
import 'dart:io';

import 'package:omniden_catalog/omniden_catalog.dart';
import 'package:test/test.dart';

const repo = '../..';

String read(String path) => File('$repo/$path').readAsStringSync();

/// Every GPIO a phrase names: `0, 2, 4, 12 to 15 and 25 to 27`.
Set<int> namedGpios(String phrase) => {
  for (final m in RegExp(r'(\d+)(?: to (\d+))?').allMatches(phrase))
    for (
      var g = int.parse(m.group(1)!);
      g <= int.parse(m.group(2) ?? m.group(1)!);
      g++
    )
      g,
};

/// Each board's GPIOs in a Dart map of int sets, with its spreads and
/// `for (var i = a; i <= b; i++) i` loops.
Map<String, Set<int>> intSetMap(String text) {
  final out = <String, Set<int>>{};
  String? board;
  for (final line in text.split('\n')) {
    final open = RegExp(r"^  '(\w+)': \{(.*)$").firstMatch(line);
    if (open != null) board = open.group(1);
    if (board == null) continue;
    var body = open?.group(2) ?? line;
    final set = out.putIfAbsent(board, () => {});
    for (final loop in RegExp(
      r'for \(var i = (\d+); i <= (\d+); i\+\+\) i',
    ).allMatches(body)) {
      for (
        var g = int.parse(loop.group(1)!);
        g <= int.parse(loop.group(2)!);
        g++
      ) {
        set.add(g);
      }
    }
    body = body.replaceAll(
      RegExp(r'for \(var i = \d+; i <= \d+; i\+\+\) i'),
      '',
    );
    set.addAll([
      for (final m in RegExp(r'\b\d+\b').allMatches(body))
        int.parse(m.group(0)!),
    ]);
    if (line.trimRight().endsWith('},')) board = null;
  }
  return out;
}

void main() {
  final catalog = builtInCatalog;

  test(
    'the sample checker allows exactly each sample board\'s header GPIOs',
    () {
      final source = read('packages/omniden_app/tool/samples.dart');
      final start = source.indexOf('final _headerGpios = <String, Set<int>>{');
      expect(start, isNot(-1), reason: 'the table moved');
      final table = source.substring(start, source.indexOf('\n};', start));
      final legacy = intSetMap(table.substring(table.indexOf('\n') + 1));
      expect(legacy.keys.toSet(), {
        for (final b in catalog.boards)
          if (b.release.samples) b.id,
      });
      for (final MapEntry(key: id, value: gpios) in legacy.entries) {
        expect(gpios, catalog.board(id).headerGpios.toSet(), reason: id);
      }
    },
  );

  group('the simulator\'s ADC2 warning', () {
    final source = read('packages/omniden_sim/lib/src/runner/board_hal.dart');
    final text = RegExp(
      r"analogRead on GPIO ([^;']+) fails; use GPIO ([^.']+)\.",
    ).firstMatch(source);

    test('names the classic ESP32\'s ADC2 pins as the ones that fail', () {
      expect(text, isNotNull, reason: 'the warning text moved');
      final esp32 = catalog.board('esp32');
      expect(namedGpios(text!.group(1)!), {
        for (final g in esp32.pinsWith(PinCap.analog))
          if (esp32.analogNoWifi(g)) g,
      });
    });

    test('offers the ESP32 range 32 to 39 in their place', () {
      final esp32 = catalog.board('esp32');
      final offered = namedGpios(text!.group(2)!);
      // GPIO 37 and 38 are in that range on the chip, but the WROOM-32E
      // module on the DevKitC brings neither out, so the catalogue's ADC1
      // pins are the range without them.
      expect(
        offered.difference({37, 38}),
        esp32
            .pinsWith(PinCap.analog)
            .where((g) => esp32.readsAnalog(g, wifiOn: true))
            .toSet(),
      );
    });

    test('is the same text on every board with an ADC2 that Wi-Fi blocks', () {
      final boards = {
        for (final b in catalog.boards)
          if (b.simulate.ready.isNotEmpty && b.pins.keys.any(b.analogNoWifi))
            b.id,
      };
      // The text names the classic ESP32's pins, so on the S3 (ADC2 on GPIO
      // 11 to 20, ADC1 on 1 to 10) its advice is wrong. The consumer switch
      // words it from the board's own pins.
      expect(boards, {'esp32', 'esp32s3'});
      final s3 = catalog.board('esp32s3');
      final s3Blocked = {
        for (final g in s3.pinsWith(PinCap.analog))
          if (s3.analogNoWifi(g)) g,
      };
      expect(namedGpios(text!.group(1)!), isNot(s3Blocked));
      expect(s3Blocked, {for (var g = 11; g <= 20; g++) g});
    });
  });
}
