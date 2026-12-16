import 'package:flutter/material.dart';

import '../../api/engine_calls.dart';
import '../../api/tv_calls.dart';
import '../design/tokens.dart' show LightWhite;
import '../devices/device_text.dart';

/// How a Home tile shows a device's live state: the colour a light glows,
/// the reading a sensor or TV shows big, and the line under the name.

/// The colour a light that is on glows: its own colour when it reports
/// one, its white from warm to cool, or a plain warm white. Null for a
/// device that is not a light (the tile uses the accent).
Color? tileTint(DeviceView d) {
  if (powerOf(d) != true) return null;
  final s = d.state;
  if (d.capabilityOf('color_rgb') != null &&
      s['r'] is num &&
      s['g'] is num &&
      s['b'] is num) {
    final r = (s['r'] as num).toInt().clamp(0, 255);
    final g = (s['g'] as num).toInt().clamp(0, 255);
    final b = (s['b'] as num).toInt().clamp(0, 255);
    if (r + g + b > 0) return LightWhite.reported(r, g, b);
  }
  final k = kelvinNow(d);
  if (k != null) return whiteOf(k);
  if (brightnessOf(d) != null) return LightWhite.warm;
  return null;
}

/// A light's white at [kelvin]: amber at 2200 K, pale at 6500 K.
Color whiteOf(double kelvin) => Color.lerp(
  LightWhite.warm,
  LightWhite.cool,
  ((kelvin - 2200) / (6500 - 2200)).clamp(0.0, 1.0),
)!;

/// Whether [d] has a power to switch from Home: a TV, or anything with a
/// toggle except a phone, whose first toggle is its torch.
bool hasMainPower(DeviceView d) => switch (kindOf(d)) {
  // A TV waiting to be paired takes nothing yet, so it has no switch.
  DeviceKind.tv => !tvNeedsPairing(d),
  DeviceKind.phone => false,
  _ => d.hasPower,
};

/// A phone's line: whether its screen is on, and its battery.
String phoneLine(DeviceView d) {
  final s = d.state;
  return [
    ?_screenWords(d),
    if (s['battery'] case final num b)
      '${b.round()}% battery${s['charging'] == true ? ', charging' : ''}',
  ].join(' · ');
}

String? _screenWords(DeviceView d) => switch (d.state['screen_on']) {
  true => 'Screen on',
  false => 'Screen off',
  _ => null,
};

/// The big line of a tile: a sensor's reading, a phone's battery, or the
/// app on a TV that is on. Null when the name and state line say enough.
String? tileReading(DeviceView d) {
  if (!d.online) return null;
  switch (kindOf(d)) {
    case DeviceKind.phone:
      final b = d.state['battery'];
      return b is num ? '${b.round()}%' : null;
    case DeviceKind.sensor:
      return sensorReading(d);
    case DeviceKind.simple when !d.hasPower:
      return sensorReading(d);
    default:
      return null;
  }
}

/// The short state under a tile's name ("On · 90%"). With a
/// [tileReading] leading the line, it carries what is left: a TV's
/// "Playing · vol 35", nothing for a sensor.
String? tileState(DeviceView d) {
  if (tvNeedsPairing(d)) return notPaired;
  if (d.online && kindOf(d) == DeviceKind.phone) {
    final line = tileReading(d) == null
        ? phoneLine(d)
        : [
            ?_screenWords(d),
            if (d.state['charging'] == true) 'charging',
          ].join(' · ');
    if (line.isNotEmpty) return line;
    // The battery already leads the line as the reading, so only the
    // Wi-Fi follows it, never the battery a second time.
    if (tileReading(d) != null) {
      final ssid = d.state['wifi_ssid'];
      return ssid is String && ssid.isNotEmpty ? ssid : null;
    }
    return stateLine(d);
  }
  // A TV on a tile says it is on and how loud, "On · vol 5", like a
  // light's "On · 90%". The app it shows is on its page.
  if (d.online && kindOf(d) == DeviceKind.tv) {
    final s = TvState.ofDevice(d.json);
    if (!s.isOn || d.state['reachable'] == false) return stateLine(d);
    return [
      switch (s.playing) {
        'playing' => 'Playing',
        'paused' => 'Paused',
        _ => 'On',
      },
      if (s.volume != null) 'vol ${s.volume}',
    ].join(' · ');
  }
  // A light that is on says so in a short phrase with its level, "On ·
  // 90%". Its white or colour is on its page, and its own colour on the
  // tile already shows it.
  if (d.online &&
      kindOf(d) == DeviceKind.simple &&
      d.hasPower &&
      powerOf(d) == true) {
    final level = brightnessOf(d);
    final v = level == null ? null : d.state[level['stateKey']];
    return ['On', if (v is num) levelText(level!, v)].join(' · ');
  }
  final reading = tileReading(d);
  if (reading == null) return stateLine(d);
  if (kindOf(d) != DeviceKind.tv) return null;
  final s = TvState.ofDevice(d.json);
  final line = [
    if (s.playing == 'playing') 'Playing',
    if (s.playing == 'paused') 'Paused',
    if (s.volume != null) 'vol ${s.volume}',
  ].join(' · ');
  return line.isEmpty ? 'On' : line;
}
