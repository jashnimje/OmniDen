import 'platform_parity.dart';

/// The comment lines the rendered tables sit between in the design doc.
const parityDocStart = '<!-- platform-parity:start -->';
const parityDocEnd = '<!-- platform-parity:end -->';

String _kindLabel(PathKind kind) => switch (kind) {
  PathKind.native => 'Native',
  PathKind.hub => 'Hub',
  PathKind.board => 'Board',
  PathKind.blocked => 'Blocked',
  PathKind.open => 'Gap',
};

String _cell(PlatformPath path) => '${_kindLabel(path.kind)}. ${path.how}';

/// The matrix as markdown: one table per area, then every path that is not
/// native with its rule or plan. Generated from [features], never edited by
/// hand.
String renderParityMatrix([List<ParityFeature>? features]) {
  final list = features ?? platformParity;
  final out = StringBuffer();
  final header =
      '| Feature | ${AppPlatform.values.map((p) => p.label).join(' | ')} |';
  final rule = '| --- |${' --- |' * AppPlatform.values.length}';
  for (final area in parityAreas) {
    final rows = list.where((f) => f.area == area).toList();
    if (rows.isEmpty) continue;
    out
      ..writeln('### $area')
      ..writeln()
      ..writeln(header)
      ..writeln(rule);
    for (final f in rows) {
      final cells = AppPlatform.values.map((p) => _cell(f[p])).join(' | ');
      out.writeln('| ${f.name} | $cells |');
    }
    out.writeln();
  }
  out
    ..writeln('### Every path that is not native')
    ..writeln()
    ..writeln('| Feature | Platform | Path | Detail |')
    ..writeln('| --- | --- | --- | --- |');
  for (final f in list) {
    for (final p in AppPlatform.values) {
      final path = f[p];
      final detail = switch (path.kind) {
        PathKind.native => null,
        PathKind.hub || PathKind.board => switch (path.plan) {
          final plan? => '${path.how}. Native plan: $plan',
          null => path.how,
        },
        PathKind.blocked => 'Rule: ${path.rule}. Shows: ${path.how}',
        PathKind.open => 'Plan: ${path.plan} Shows: ${path.how}',
      };
      if (detail == null) continue;
      out.writeln(
        '| ${f.name} | ${p.label} | ${_kindLabel(path.kind)} | $detail |',
      );
    }
  }
  return out.toString().trimRight();
}

/// [doc] with the text between [parityDocStart] and [parityDocEnd] replaced
/// by [renderParityMatrix]. Throws [FormatException] when a marker is
/// missing.
String withParityMatrix(String doc, [List<ParityFeature>? features]) {
  final start = doc.indexOf(parityDocStart);
  final end = doc.indexOf(parityDocEnd);
  if (start < 0 || end < start) {
    throw const FormatException('the doc has no platform-parity markers');
  }
  return '${doc.substring(0, start + parityDocStart.length)}\n\n'
      '${renderParityMatrix(features)}\n\n'
      '${doc.substring(end)}';
}
