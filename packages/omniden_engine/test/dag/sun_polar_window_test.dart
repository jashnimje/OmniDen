import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

/// Tromsø, north of the Arctic Circle: the polar night ends on 15 January
/// 2027 (sunrise 10:35, sunset 11:12 UTC), the midnight sun starts after
/// the sunset of 17 May (22:19 UTC) and ends with the sunset of 26 July
/// (22:17 UTC, the sun up again at 23:24).
const _tromso = (latitude: 69.65, longitude: 18.96);

/// Longyearbyen on Svalbard, further north still.
const _svalbard = (latitude: 78.22, longitude: 15.65);

/// The Antarctic coast at McMurdo, where December is the polar day.
const _mcmurdo = (latitude: -77.85, longitude: 166.67);

bool _dark(DateTime at, HomeLocation home) =>
    inSunWindow(at, home, after: SunEvent.sunset, before: SunEvent.sunrise);

bool _light(DateTime at, HomeLocation home) =>
    inSunWindow(at, home, after: SunEvent.sunrise, before: SunEvent.sunset);

void main() {
  group('the sun window on the days the polar night and day begin and end', () {
    test('the first sunrise after the polar night: dark until it, light '
        'between it and the sunset, dark after', () {
      final day = DateTime.utc(2027, 1, 15);
      expect(sunEventOn(day, SunEvent.sunrise, _tromso)!.hour, 10);
      for (final h in [0, 3, 6, 9, 10]) {
        final at = DateTime.utc(2027, 1, 15, h);
        expect(
          (_dark(at, _tromso), _light(at, _tromso)),
          (true, false),
          reason: '$h:00',
        );
      }
      final noonish = DateTime.utc(2027, 1, 15, 10, 50);
      expect(
        (_dark(noonish, _tromso), _light(noonish, _tromso)),
        (false, true),
      );
      final evening = DateTime.utc(2027, 1, 15, 18);
      expect(
        (_dark(evening, _tromso), _light(evening, _tromso)),
        (true, false),
      );
    });

    test('the midnight sun is light from its first day, not dark for the '
        'days after the last sunset', () {
      for (final at in [
        DateTime.utc(2027, 5, 18, 12),
        DateTime.utc(2027, 5, 19, 0),
        DateTime.utc(2027, 5, 19, 12),
        DateTime.utc(2027, 6, 21, 0),
      ]) {
        expect(
          (_dark(at, _tromso), _light(at, _tromso)),
          (false, true),
          reason: '$at',
        );
      }
    });

    test('the first sunset after the midnight sun: light until it, dark '
        'until the sun is up again', () {
      for (final h in [0, 6, 12, 18, 21]) {
        final at = DateTime.utc(2027, 7, 26, h);
        expect(
          (_dark(at, _tromso), _light(at, _tromso)),
          (false, true),
          reason: '$h:00',
        );
      }
      final night = DateTime.utc(2027, 7, 26, 23);
      expect((_dark(night, _tromso), _light(night, _tromso)), (true, false));
    });

    test('every hour of a year is dark or light, never both and never '
        'neither, in the Arctic and the Antarctic', () {
      for (final home in [_tromso, _svalbard, _mcmurdo]) {
        for (
          var at = DateTime.utc(2027, 1, 1);
          at.isBefore(DateTime.utc(2028, 1, 1));
          at = at.add(const Duration(hours: 1))
        ) {
          expect(
            _dark(at, home) != _light(at, home),
            isTrue,
            reason: '$home at $at',
          );
        }
      }
    });

    test('the polar night and day hold at their middle', () {
      expect(_dark(DateTime.utc(2026, 12, 21, 12), _svalbard), isTrue);
      expect(_light(DateTime.utc(2026, 12, 21, 12), _mcmurdo), isTrue);
      expect(_light(DateTime.utc(2027, 6, 21, 0), _svalbard), isTrue);
      expect(_dark(DateTime.utc(2027, 6, 21, 0), _mcmurdo), isTrue);
    });

    test('the next sunrise after the polar night is its end, and none '
        'comes in the midnight sun until it ends', () {
      final rise = nextSunTrigger(
        DateTime.utc(2026, 12, 21, 12),
        SunEvent.sunrise,
        _tromso,
      )!;
      expect(rise.toIso8601String().substring(0, 10), '2027-01-15');
      final set = nextSunTrigger(
        DateTime.utc(2027, 5, 19, 12),
        SunEvent.sunset,
        _tromso,
      )!;
      expect(set.toIso8601String().substring(0, 10), '2027-07-26');
    });
  });
}
