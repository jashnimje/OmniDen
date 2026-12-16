import 'dart:convert';
import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_engine/src/devices/atv/atv_channel.dart'
    show atvKeycode;
import 'package:omniden_engine/src/devices/tv/tizen_protocol.dart';
import 'package:omniden_engine/src/devices/tv/tv_protocol.dart';
import 'package:omniden_engine/src/devices/tv/webos_protocol.dart';

/// The drivers/ folder, read from disk, so a new manifest is in every table
/// test here without editing it.
Map<String, Map<String, Object?>> driverFiles() => {
  for (final f in Directory('../../drivers').listSync().whereType<File>().where(
    (f) => f.path.endsWith('.omni_driver.json'),
  ))
    f.uri.pathSegments.last.replaceFirst('.omni_driver.json', ''):
        Map<String, Object?>.from(jsonDecode(f.readAsStringSync()) as Map),
};

/// Strings tried in order against a string param's pattern. The first one
/// that fits is the sample, so the plainest real value comes first.
const _stringCandidates = [
  'home',
  'com.example.app',
  'https://example.com/a',
  '0x20',
  '07:30',
  '00:01:30',
  'ff8800',
  '12',
  'nginx',
  'tv.fixture',
  'Hello there',
];

/// A value [pattern] accepts, or null when no candidate fits (a new driver
/// then needs one added above).
String? sampleString(RegExp? pattern) {
  if (pattern == null) return 'Hello there';
  for (final c in _stringCandidates) {
    if (pattern.hasMatch(c)) return c;
  }
  return null;
}

/// A number inside the param's range, whole when the range is.
num sampleNumber(ParamSpec p) {
  final lo = p.min;
  final hi = p.max;
  final num v = lo != null && hi != null
      ? lo + (hi - lo) / 2
      : lo != null
      ? lo + 1
      : hi != null
      ? hi - 1
      : 50;
  return p.integer || (lo is int && hi is int) || (lo == null && hi == null)
      ? v.round()
      : v;
}

Object? sampleValue(ParamSpec p) => switch (p.type) {
  ParamType.number => sampleNumber(p),
  ParamType.boolean => true,
  ParamType.string => sampleString(p.pattern),
  ParamType.enumeration => p.values.first,
};

/// A value of the wrong type for [p], which validation must refuse.
Object wrongValue(ParamSpec p) => switch (p.type) {
  ParamType.number => 'not a number',
  ParamType.boolean => 'yes',
  ParamType.string => 42,
  ParamType.enumeration => '__not_a_value__',
};

/// Params that pass [c]'s validation: every required one, and the optional
/// ones too when [withOptional].
Map<String, Object?> sampleParams(
  CapabilitySpec c, {
  bool withOptional = false,
}) => {
  for (final MapEntry(:key, :value) in c.params.entries)
    if (!value.optional || withOptional) key: sampleValue(value),
};

/// The plain settings a device of [manifest] gets in a table test: every
/// non-secret setting its templates read as `device.*`, with a value its
/// pattern takes.
Map<String, Object?> sampleSettings(DriverManifest manifest) {
  final used = RegExp(r'device\.([A-Za-z_]+)');
  final source = jsonEncode([
    for (final c in manifest.capabilities) c.command,
    manifest.statePoll,
    manifest.statePush,
  ]);
  final keys = {for (final m in used.allMatches(source)) m.group(1)!};
  return {
    for (final s in manifest.settings)
      if (!s.secret && keys.contains(s.key))
        s.key: s.pattern == null
            ? 'fixture_${s.key.toLowerCase()}'
            : sampleString(s.pattern),
  };
}

/// What a channel of [type] would put on the wire for [request], checked
/// the way the real channel checks it before sending. Throws what the real
/// channel throws for a command it cannot send.
Object? wireFor(TransportType type, ChannelRequest request) {
  const renderer = TemplateRenderer();
  if (type == TransportType.exec) {
    final argv = renderArgv(request.command, request.context);
    if (request.device.host != 'local') checkSshArgv(argv);
    return argv;
  }
  final rendered = renderer.render(request.command, request.context);
  switch (type) {
    case TransportType.adb:
      AdbAction.parse(rendered);
    case TransportType.websocket:
      final webOs = request.manifest.transport.options['protocol'] == 'webos';
      if (rendered is Map && rendered['wakeOnLan'] == true) break;
      if (webOs && rendered is Map && rendered['button'] != null) {
        final map = rendered['buttonMap'];
        if (map is Map && !map.containsKey(rendered['button'])) {
          throw ArgumentError('${rendered['button']} is not in the buttonMap');
        }
        break;
      }
      (webOs ? const WebOsProtocol() : const TizenProtocol() as TvProtocol)
          .parse(rendered);
    case TransportType.atvremote:
      if (rendered is Map && rendered['op'] == 'key') {
        atvKeycode(rendered['key']);
      }
    default:
  }
  return rendered;
}

/// A channel that checks and records each request instead of sending it,
/// and answers with [reply] or fails with [failWith].
class RecordingChannel implements DriverChannel {
  RecordingChannel(this.type);

  final TransportType type;
  final sent = <(ChannelRequest, Object?)>[];
  Map<String, Object?> Function(ChannelRequest request)? reply;
  Object? failWith;

  @override
  Future<ChannelReply> send(ChannelRequest request) async {
    final wire = wireFor(type, request);
    if (failWith != null) throw failWith!;
    sent.add((request, wire));
    return ChannelReply(reply?.call(request) ?? const {});
  }
}

/// [inner] placed where a simple JSONPath (`$.a`, `$.a.b`, `$.a[0]`,
/// `$['1']`) reads it, or null for a path this cannot build.
Map<String, Object?>? wrapAt(String? path, Map<String, Object?> inner) {
  if (path == null || path == r'$') return inner;
  final steps = RegExp(r"\.([A-Za-z_][A-Za-z0-9_]*)|\[(\d+)\]|\['([^']+)'\]");
  if (!path.startsWith(r'$')) return null;
  final rest = path.substring(1);
  final matches = steps.allMatches(rest).toList();
  if (matches.map((m) => m.group(0)).join() != rest) return null;
  Object? value = inner;
  for (final m in matches.reversed) {
    final index = m.group(2);
    value = index != null
        ? [
            for (var i = 0; i < int.parse(index); i++) <String, Object?>{},
            value,
          ]
        : {(m.group(1) ?? m.group(3))!: value};
  }
  return value is Map<String, Object?> ? value : null;
}
