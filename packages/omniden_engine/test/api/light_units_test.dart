import 'package:omniden_engine/omniden_engine.dart';
import 'package:test/test.dart';

/// A light's values in its own units, back in the words people read: a
/// brightness as a percent and a white in kelvin, the other way from what
/// rooms and the sun helpers send.
void main() {
  Map<String, Object?> level(
    String id,
    Map<String, Object?> value, {
    String type = 'level',
  }) => {
    'id': id,
    'type': type,
    'params': {'value': value},
  };

  test('a bridge brightness of 1 to 254 reads as a percent', () {
    final bri = level('brightness', {'min': 1, 'max': 254});
    expect(deviceToPercent(bri, 254), 100);
    expect(deviceToPercent(bri, 127), 50);
    expect(deviceToPercent(bri, 999), 100);
  });

  test('a brightness already in percent is itself', () {
    expect(
      deviceToPercent(level('dimmer', {'min': 0, 'max': 100, 'unit': '%'}), 40),
      40,
    );
    expect(deviceToPercent(level('brightness', {'max': 0}), 7), 7);
  });

  test('a white in mireds, kelvin or a scale of its own reads in kelvin', () {
    final mired = level('color_temp', {
      'min': 153,
      'max': 500,
      'unit': 'mired',
    });
    expect(deviceToKelvin(mired, 250), 4000);
    expect(deviceToKelvin(mired, 0), isNull);
    expect(isWhiteScale(mired), isTrue);
    final kelvin = level('white', {'unit': 'K'});
    expect(deviceToKelvin(kelvin, 2700), 2700);
    final warmth = level('white', {}, type: 'color_temp');
    expect(deviceToKelvin(warmth, 3000), 3000);
    expect(isWhiteScale(warmth), isFalse);
    // Tuya's 0 warm to 1000 cool, the scale kelvinToDevice writes to.
    final scale = level('color_temp', {'min': 0, 'max': 1000});
    expect(deviceToKelvin(scale, 0), 2700);
    expect(deviceToKelvin(scale, 1000), 6500);
    expect(deviceToKelvin(scale, 500), 4600);
    expect(
      deviceToKelvin(level('color_temp', {'min': 5, 'max': 5}), 5),
      isNull,
    );
  });
}
