import '../dag/message_parts.dart' show mqttTopicMatches;
import '../devices/device.dart';
import '../manifest/driver_manifest.dart';
import '../template/template_renderer.dart';

/// The topics an MQTT device of [manifest] uses with its [device] settings:
/// the topic of each command and each topic its state comes in on. A
/// topic whose template names a setting the device lacks is left out.
Set<String> deviceMqttTopics(Device device, DriverManifest manifest) {
  if (manifest.transport.type != TransportType.mqtt) return const {};
  const renderer = TemplateRenderer();
  final context = TemplateContext(device: device.settings);
  String? topic(Object? template) {
    if (template is! String) return null;
    try {
      final t = '${renderer.render(template, context)}';
      return t.isEmpty ? null : t;
    } on TemplateException {
      return null;
    }
  }

  final push = manifest.statePush;
  final refresh = push?['refresh'];
  return {
    for (final c in manifest.capabilities)
      if (c.command case {'topic': final Object? t}) ?topic(t),
    for (final w in push?['topics'] as List? ?? const [])
      if (w is Map) ?topic(w['topic']),
    if (refresh is Map) ?topic(refresh['topic']),
  };
}

/// Why an agent may not publish on [topic], or null when a device of its
/// house uses that topic ([used], each a topic or a filter with `+` or
/// `#`). An agent that sets the home up drives its devices, not the rest
/// of a broker other programs share.
String? agentPublishRefusal(Object? topic, Set<String> used) {
  if (topic is! String) return null;
  if (used.any((u) => u == topic || mqttTopicMatches(u, topic))) return null;
  return 'mqtt.publish on $topic is for the user only: no device of this '
      'house uses that topic, and other programs may share the broker';
}
