import 'dart:io';

import 'package:omniden_engine/omniden_engine.dart';

/// Rewrites the matrix tables in `docs/design/platform-parity-design.md`
/// from `lib/src/platform/platform_parity.dart`, the one source.
///
/// Run from `packages/omniden_engine`: `dart run tool/platform_parity_doc.dart`.
const docPath = '../../docs/design/platform-parity-design.md';

void main() {
  final problems = parityProblems();
  if (problems.isNotEmpty) {
    stderr.writeln(problems.join('\n'));
    exitCode = 1;
    return;
  }
  final file = File(docPath);
  file.writeAsStringSync(withParityMatrix(file.readAsStringSync()));
  stdout.writeln('Wrote ${file.path}');
}
