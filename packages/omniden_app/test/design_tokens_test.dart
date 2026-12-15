import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The token test of docs/design/ui-system-design.md (Enforcement): every
/// screen file under `lib/ui/`, outside the design layer, is counted for
/// what a screen should name as a role instead of writing by hand: raw
/// spacing, radius and icon numbers, text sizes and weights, colour
/// literals, and the raw Material widgets the components replace. The
/// counts must match `test/design_tokens_allowlist.txt`, one `path: count`
/// line per file, seeded with the counts when the test came in.
///
/// The list is a ratchet. A file not on it may not have a hit, a file may
/// not go over its line, and a file that goes under it fails until its
/// line is lowered, so each batch lowers the list toward zero. Run with
/// `UPDATE_TOKEN_ALLOWLIST=1` to write the list as the files stand, and
/// review the diff: only lower lines belong in it.
///
/// Drawing code (the simulator's part art, the breadboard and schematic
/// painters, the workbench canvas) is the one lasting exception: it is on
/// its own list, `test/design_tokens_canvas_allowlist.txt`, for the sizes
/// of what it draws only. Its colours live in `lib/ui/design/canvas/`, so
/// a colour written in a painter fails.
void main() {
  final root = Directory('lib/ui');
  final listFile = File('test/design_tokens_allowlist.txt');
  final canvasFile = File('test/design_tokens_canvas_allowlist.txt');

  Map<String, int> read(File f) => {
    if (f.existsSync())
      for (final line in f.readAsLinesSync())
        if (line.trim().isNotEmpty && !line.startsWith('#'))
          line.split(':').first.trim(): int.parse(line.split(':').last.trim()),
  };

  test('screens stay on the design tokens', () {
    final counts = <String, int>{};
    final colours = <String, int>{};
    for (final f in root.listSync(recursive: true).whereType<File>()) {
      final path = f.path.substring(root.path.length + 1);
      if (!path.endsWith('.dart') || path.startsWith('design/')) continue;
      final source = stripComments(f.readAsStringSync());
      final n = tokenHits(source);
      if (n > 0) counts[path] = n;
      colours[path] = colourHits(source);
    }
    final drawing = read(canvasFile);
    final sorted = counts.keys.toList()..sort();
    String lines(Iterable<String> paths) =>
        [for (final p in paths) '$p: ${counts[p]}\n'].join();
    if (Platform.environment['UPDATE_TOKEN_ALLOWLIST'] == '1') {
      listFile.writeAsStringSync(
        lines(sorted.where((p) => !drawing.containsKey(p))),
      );
      canvasFile.writeAsStringSync(lines(sorted.where(drawing.containsKey)));
    }
    final allowed = {...read(listFile), ...read(canvasFile)};
    final problems = <String>[
      for (final p in drawing.keys)
        if ((colours[p] ?? 0) > 0)
          '$p is drawing code with ${colours[p]} colours of its own: '
              'move them to lib/ui/design/canvas/',
      for (final p in sorted)
        if (!allowed.containsKey(p))
          '$p has ${counts[p]} raw values and is not on the list'
        else if (counts[p]! > allowed[p]!)
          '$p went up from ${allowed[p]} to ${counts[p]}'
        else if (counts[p]! < allowed[p]!)
          '$p went down from ${allowed[p]} to ${counts[p]}: lower its line',
      for (final p in allowed.keys)
        if (!counts.containsKey(p)) '$p is clean: take it off the list',
    ];
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('the counter sees each kind of raw value', () {
    String code(String body) => stripComments('void f() { $body }');
    expect(tokenHits(code('EdgeInsets.all(12);')), 1);
    expect(tokenHits(code('EdgeInsets.all(OmniSpace.md);')), 0);
    expect(tokenHits(code('EdgeInsets.zero; SizedBox(height: 0);')), 0);
    expect(tokenHits(code('SizedBox(width: 110, child: x);')), 1);
    expect(tokenHits(code('BorderRadius.circular(8); Radius.circular(4);')), 2);
    expect(tokenHits(code('Icon(i, size: 18);')), 1);
    expect(tokenHits(code('TextStyle(fontSize: 14, height: 1.2);')), 3);
    expect(tokenHits(code('x.copyWith(fontWeight: FontWeight.w600);')), 1);
    expect(tokenHits(code('Color(0xFF00FF00); Colors.red;')), 2);
    expect(tokenHits(code('Colors.transparent;')), 0);
    expect(tokenHits(code('Scaffold(); showDialog(); TextField();')), 3);
    expect(tokenHits(code('// Color(0xFF000000)\n')), 0);
    expect(tokenHits(code("'Color(' ;")), 0);
  });
}

/// The constructors whose raw number arguments count, once per call.
const _numbered = [
  'EdgeInsets',
  'EdgeInsetsDirectional',
  'SizedBox',
  'BorderRadius.circular',
  'Radius.circular',
];

/// Raw widgets and calls the components replace, once per use.
final _raw = RegExp(
  r'\b(TextStyle\(|OmniColors\.|Scaffold\(|AlertDialog\(|showDialog\b|'
  r'showModalBottomSheet\b|CircularProgressIndicator\(|TextField\()',
);
final _colours = RegExp(
  r'\bColor\(|\bColor\.from(ARGB|RGBO)\b|\bColors\.(?!transparent\b)\w+',
);
final _typeProps = RegExp(r'\b(fontSize|fontWeight):');
final _iconSize = RegExp(r'\bsize:\s*(\d+(\.\d+)?)');
final _number = RegExp(r'(?<![\w.])(\d+(\.\d+)?)(?![\w.])');

/// How many colour literals [source] (comments and strings removed)
/// holds.
int colourHits(String source) => _colours.allMatches(source).length;

/// How many raw values [source] (comments and strings removed) holds.
int tokenHits(String source) {
  var hits = 0;
  for (final name in _numbered) {
    final at = RegExp('(?<![\\w.])${RegExp.escape(name)}(\\.\\w+)?\\(')
        .allMatches(source);
    for (final m in at) {
      final args = _args(source, m.end);
      if (_number.allMatches(args).any((n) => double.parse(n[1]!) != 0)) {
        hits++;
      }
    }
  }
  hits += _iconSize
      .allMatches(source)
      .where((m) => double.parse(m[1]!) != 0)
      .length;
  hits += _typeProps.allMatches(source).length;
  for (final m in RegExp(r'\bTextStyle\(').allMatches(source)) {
    hits += RegExp(r'\bheight:').allMatches(_args(source, m.end)).length;
  }
  hits += _colours.allMatches(source).length;
  hits += _raw.allMatches(source).length;
  return hits;
}

/// The text between the open paren before [from] and its closing paren.
String _args(String s, int from) {
  var depth = 1;
  for (var i = from; i < s.length; i++) {
    final c = s[i];
    if (c == '(') depth++;
    if (c == ')' && --depth == 0) return s.substring(from, i);
  }
  return s.substring(from);
}

/// [source] with its comments removed and every string emptied, so words
/// in a comment or a label never count.
String stripComments(String source) {
  final out = StringBuffer();
  var i = 0;
  while (i < source.length) {
    final c = source[i];
    final next = i + 1 < source.length ? source[i + 1] : '';
    if (c == '/' && next == '/') {
      while (i < source.length && source[i] != '\n') {
        i++;
      }
    } else if (c == '/' && next == '*') {
      final end = source.indexOf('*/', i + 2);
      i = end < 0 ? source.length : end + 2;
    } else if (c == "'" || c == '"') {
      final triple = source.startsWith(c * 3, i);
      final quote = triple ? c * 3 : c;
      final raw = i > 0 && source[i - 1] == 'r';
      i += quote.length;
      while (i < source.length && !source.startsWith(quote, i)) {
        if (!raw && source[i] == r'\') i++;
        i++;
      }
      i += quote.length;
      out.write('""');
    } else {
      out.write(c);
      i++;
    }
  }
  return out.toString();
}
