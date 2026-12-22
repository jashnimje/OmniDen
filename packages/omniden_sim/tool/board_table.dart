import 'dart:io';

import 'package:omniden_sim/omniden_sim.dart';

/// Rewrites the board table in `FORMAT.md` from the catalogue. Run from
/// `packages/omniden_sim`: `dart run tool/board_table.dart`. With `--check`
/// it writes nothing and fails when the table is stale.
void main(List<String> args) {
  final file = File('FORMAT.md');
  final text = file.readAsStringSync();
  final fresh = withBoardTable(text);
  if (args.contains('--check')) {
    if (fresh != text) {
      stderr.writeln(
        'FORMAT.md\'s board table is stale. Run: dart run tool/board_table.dart',
      );
      exitCode = 1;
    }
    return;
  }
  file.writeAsStringSync(fresh);
  stdout.writeln('wrote FORMAT.md');
}
