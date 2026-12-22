import 'dart:io';

import 'package:omniden_catalog/omniden_catalog.dart';
import 'package:omniden_catalog/src/parse.dart' show readSources;

/// Checks board files one at a time, each with the boards it inherits from,
/// so one broken file does not hide the state of the others. Prints one
/// line per board: `ok`, or the first broken rule and the conformance
/// problems.
///
/// Run from `packages/omniden_catalog`:
/// `dart run tool/check_boards.dart [file.board.yaml ...]`. With no files
/// it checks every board in `boards/`.
void main(List<String> args) {
  final all = boardSources(Directory('../../boards'));
  final names = args.isEmpty
      ? all.keys.toList()
      : [for (final a in args) a.split('/').last];
  final results = checkBoards(all, names);
  for (final MapEntry(key: name, value: problem) in results.entries) {
    stdout.writeln('$name: ${problem ?? 'ok'}');
  }
  final passed = results.values.where((p) => p == null).length;
  stdout.writeln('$passed of ${names.length} boards pass');
  if (passed < names.length) exitCode = 1;
}

/// Each of [names] from [all] (file sources by name), with null when it
/// passes or the first broken rule and its conformance problems.
Map<String, String?> checkBoards(Map<String, String> all, List<String> names) =>
    {for (final name in names) name: _check(all, name)};

String? _check(Map<String, String> all, String name) {
  final text = all[name];
  if (text == null) return 'no such file in boards/';
  final chain = <String, String>{name: text};
  try {
    final own = readSources({name: text})[name]!;
    var current = own;
    for (
      var parent = current['inherits'];
      parent is String;
      parent = current['inherits']
    ) {
      final file = '$parent$boardFileSuffix';
      final parentText = all[file];
      if (parentText == null) return 'inherits $parent, which has no file';
      if (chain.containsKey(file)) return 'inherits in a loop through $parent';
      chain[file] = parentText;
      current = readSources({file: parentText})[file]!;
    }
    // A board on another board's firmware profile needs that board too.
    final firmware = own['firmware'];
    if (firmware is Map && firmware['profile'] is String) {
      final file = '${firmware['profile']}$boardFileSuffix';
      if (all[file] case final profileText?) chain[file] = profileText;
    }
    final problems = conformanceProblems(
      Catalog.parse(chain).board(own['id'] as String),
    );
    return problems.isEmpty ? null : problems.join('; ');
  } on CatalogException catch (e) {
    return e.message;
  }
}
