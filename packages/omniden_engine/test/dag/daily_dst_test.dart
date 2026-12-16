@TestOn('mac-os || linux')
@Timeout(Duration(seconds: 120))
library;

import 'dart:io';

import 'package:test/test.dart';

/// Runs `daily_dst_main.dart` in [tz], since the local zone of a Dart
/// process is fixed when it starts, and gives its lines.
Future<List<String>> _linesIn(String tz, String zone) async {
  final run = await Process.run(
    Platform.resolvedExecutable,
    ['run', 'test/support/daily_dst_main.dart', zone],
    environment: {'TZ': tz},
  );
  expect(run.exitCode, 0, reason: '${run.stderr}');
  return [
    for (final l
        in '${run.stdout}'.replaceAll('Running build hooks...', '').split('\n'))
      if (l.trim().isNotEmpty) l.trim(),
  ];
}

void main() {
  test('daily times, sun times, next-run words and day buckets keep to the '
      'wall clock across both summer time changes in New York', () async {
    expect(await _linesIn('America/New_York', 'new_york'), [
      // A time the spring change skips runs once, an hour later, and the
      // next day at its time again.
      'gap 3-8 03:30 EDT',
      'gap then 3-9 02:30 EDT',
      // 07:00 stays 07:00 on the wall clock, 22 hours after 08:00 the day
      // before.
      'seven 3-8 07:00 EDT after 22h',
      // A time the autumn change repeats runs once, at its first pass.
      'overlap 11-1 01:30 EDT',
      'overlap then 11-2 01:30 EST',
      'second pass 11-1 01:15 EST',
      'from second 11-2 01:30 EST',
      'previous 11-1 01:30 EDT',
      'sun 3-8 07:18 EDT 3-8 18:55 EDT',
      'sun 11-1 06:26 EST 11-1 16:52 EST',
      'rise less 30 3-8 06:48 EDT',
      'words tomorrow 7:00 AM, tomorrow 11:00 PM, Sat 07:00',
      // A day's history bucket starts at that day's own midnight.
      'buckets 11-1 00:00 EDT, 3-8 00:00 EST',
    ]);
  });

  test('a midnight that the clock change skips or repeats in Santiago runs '
      'once, on its own day', () async {
    expect(await _linesIn('America/Santiago', 'santiago'), [
      // Sunday 6 September has no 00:00: Sunday's midnight rule runs at
      // 01:00 that Sunday, not on the Saturday.
      'midnight gap 9-6 01:00 -03 weekday 7',
      'then 9-7 00:00 -03',
      'midnight overlap 4-5 00:00 -04',
      'then 4-6 00:00 -04',
      'buckets 9-5 00:00 -04, 9-6 01:00 -03',
      'sun 6 7',
    ]);
  });
}
