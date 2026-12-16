import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/api/history_calls.dart';

/// The logbook's day is the phone's, so the app sends the phone's offset
/// from UTC on that day with it: the hub may keep another time zone.
void main() {
  test('a day goes with the phone\'s offset on that day', () {
    for (final day in ['2026-01-15', '2026-07-15']) {
      final args = HistoryCalls.logbookArgs(day: day);
      expect(args['day'], day);
      expect(
        args['utcOffsetMinutes'],
        DateTime.parse(day).timeZoneOffset.inMinutes,
        reason: day,
      );
    }
  });

  // A day the clocks change in ends at its own next midnight, whose offset
  // differs from the day's start in a zone with summer time.
  test('a day also goes with the offset at its next midnight', () {
    for (final day in ['2026-03-29', '2026-10-25', '2026-07-15']) {
      final start = DateTime.parse(day);
      final next = DateTime(start.year, start.month, start.day + 1);
      expect(
        HistoryCalls.logbookArgs(day: day)['nextUtcOffsetMinutes'],
        next.timeZoneOffset.inMinutes,
        reason: day,
      );
    }
  });

  test('no day sends no offset', () {
    final args = HistoryCalls.logbookArgs();
    expect(args.containsKey('utcOffsetMinutes'), isFalse);
    expect(args.containsKey('nextUtcOffsetMinutes'), isFalse);
  });
}
