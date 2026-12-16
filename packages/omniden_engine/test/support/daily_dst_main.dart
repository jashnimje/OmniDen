/// Prints daily times, sun times, next-run words and history day buckets
/// on the 2026 summer time changes of the zone in `TZ`, one per line.
/// `daily_dst_test.dart` runs it with `TZ` set, since the local zone of a
/// Dart process is fixed when it starts.
library;

import 'package:omniden_engine/omniden_engine.dart';

/// New York, for its sunrise and sunset.
const _newYork = (latitude: 40.71, longitude: -74.01);

/// Santiago, whose clocks change at midnight.
const _santiago = (latitude: -33.45, longitude: -70.67);

String _at(DateTime t) =>
    '${t.month}-${t.day} '
    '${t.hour.toString().padLeft(2, '0')}:'
    '${t.minute.toString().padLeft(2, '0')} '
    '${t.timeZoneName}';

void main(List<String> args) {
  final zone = args.single;
  if (zone == 'new_york') {
    // Spring forward on 8 March 2026: 02:00 to 02:59 never happen.
    final gap = nextTimeOfDay(DateTime(2026, 3, 8, 1), '02:30');
    print('gap ${_at(gap)}');
    print('gap then ${_at(nextTimeOfDay(gap, '02:30'))}');
    print(
      'seven ${_at(nextTimeOfDay(DateTime(2026, 3, 7, 8), '07:00'))} '
      'after ${nextTimeOfDay(DateTime(2026, 3, 7, 8), '07:00').difference(DateTime(2026, 3, 7, 8)).inHours}h',
    );
    // Fall back on 1 November 2026: 01:00 to 01:59 happen twice.
    final once = nextTimeOfDay(DateTime(2026, 11, 1), '01:30');
    print('overlap ${_at(once)}');
    print('overlap then ${_at(nextTimeOfDay(once, '01:30'))}');
    // The second 01:15, an hour after the first 01:30 ran.
    final second = DateTime.utc(2026, 11, 1, 6, 15).toLocal();
    print('second pass ${_at(second)}');
    print('from second ${_at(nextTimeOfDay(second, '01:30'))}');
    print('previous ${_at(previousTimeOfDay(second, '01:30')!)}');
    for (final day in [DateTime(2026, 3, 8, 12), DateTime(2026, 11, 1, 12)]) {
      final rise = sunEventOn(day, SunEvent.sunrise, _newYork)!;
      final set = sunEventOn(day, SunEvent.sunset, _newYork)!;
      print('sun ${_at(rise)} ${_at(set)}');
    }
    final firstRise = nextSunTrigger(
      DateTime(2026, 3, 8),
      SunEvent.sunrise,
      _newYork,
      offsetMinutes: -30,
    )!;
    print('rise less 30 ${_at(firstRise)}');
    print(
      'words ${nextRunText(DateTime(2026, 3, 8, 7), hour12: true, now: DateTime(2026, 3, 7, 23, 30))}'
      ', ${nextRunText(DateTime(2026, 11, 1, 23), hour12: true, now: DateTime(2026, 10, 31, 23, 30))}'
      ', ${nextRunText(DateTime(2026, 11, 7, 7), hour12: false, now: DateTime(2026, 11, 1, 0, 30))}',
    );
    print(
      'buckets ${_at(rollupStart(DateTime(2026, 11, 1, 23, 30), RollupSpan.day))}'
      ', ${_at(rollupStart(DateTime(2026, 3, 8, 0, 30), RollupSpan.day))}',
    );
  } else {
    // Santiago springs forward at midnight on Sunday 6 September 2026, and
    // falls back at midnight on Sunday 5 April 2026.
    final sunday = nextTimeOfDay(
      DateTime(2026, 9, 5, 22),
      '00:00',
      days: ['sun'],
    );
    print('midnight gap ${_at(sunday)} weekday ${sunday.weekday}');
    print('then ${_at(nextTimeOfDay(sunday, '00:00'))}');
    final back = nextTimeOfDay(DateTime(2026, 4, 4, 22), '00:00');
    print('midnight overlap ${_at(back)}');
    print('then ${_at(nextTimeOfDay(back, '00:00'))}');
    final gapDay = rollupStart(DateTime(2026, 9, 6, 10), RollupSpan.day);
    final before = rollupStart(DateTime(2026, 9, 5, 23, 30), RollupSpan.day);
    print('buckets ${_at(before)}, ${_at(gapDay)}');
    final rise = sunEventOn(
      DateTime(2026, 9, 6, 12),
      SunEvent.sunrise,
      _santiago,
    )!;
    print('sun ${rise.day} ${rise.hour}');
  }
}
