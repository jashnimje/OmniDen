import 'engine_calls.dart' show Json;

/// The calls that bring a circuit in from a file and write one out, in the
/// diagram.json format online simulators use or in our own circuit file.
/// Each follows the engine's handler of the same name in
/// `sim_commands.dart`, and `omni sim import` and `omni sim export` send
/// the same.
abstract final class SimDiagramCalls {
  /// `{text, format?, name?}`: a new circuit from the file's text, with
  /// `{circuit, format, warnings: [{code, message, items?}]}` back. The
  /// format is told from the text when not given.
  static const import = 'sim.import';

  /// `{id, format}`: `{format, text, warnings}`, the circuit as a file.
  static const export = 'sim.export';

  static Json importArgs(String text) => {'text': text};

  static Json exportArgs(String id) => {'id': id, 'format': 'diagram'};

  /// The plain words of each warning in a reply.
  static List<String> warnings(Json reply) => [
    for (final w in (reply['warnings'] as List? ?? const []))
      if (w is Map && w['message'] is String) w['message'] as String,
  ];
}
