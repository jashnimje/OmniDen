import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/api/history_words.dart';
import 'package:test/test.dart';

void main() {
  test('a phone flag whose label says on reads once, on or off', () {
    final phone = DriverRegistry.withBuiltIns()['phone'];
    String? words(String key, Object? value) =>
        historyWords(HistoryEntry(DateTime.utc(2026), key, value), phone, {});
    expect(words('screen_on', true), 'Screen on');
    expect(words('screen_on', false), 'Screen off');
    expect(words('dnd_on', true), 'Do Not Disturb on');
  });
}
