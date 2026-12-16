/// Sketch code as a learner reads it: coloured by kind of word, with line
/// numbers, the lines that matter marked, and the line an error points at
/// in red. The same colouring runs inside the editor as the learner types.
library;

import 'package:flutter/material.dart';

import '../design/design.dart';

/// The monospace face code uses.
TextStyle codeStyle(BuildContext context) => OmniText.bodySmall.copyWith(
  fontFamily: 'monospace',
  fontFamilyFallback: const ['Menlo', 'Consolas', 'Roboto Mono', 'Courier'],
  height: 1.45,
  color: OmniPalette.of(context).text,
);

/// The colour of each kind of word in a sketch.
class CodeColors {
  const CodeColors({
    required this.keyword,
    required this.call,
    required this.constant,
    required this.string,
    required this.comment,
    required this.directive,
  });

  factory CodeColors.of(BuildContext context) {
    final p = OmniPalette.of(context);
    return CodeColors(
      keyword: p.condition,
      call: p.transformer,
      constant: p.trigger,
      string: p.accent,
      comment: p.muted,
      directive: p.flowControl,
    );
  }

  final Color keyword;
  final Color call;
  final Color constant;
  final Color string;
  final Color comment;
  final Color directive;
}

const _keywords = {
  'void',
  'int',
  'long',
  'unsigned',
  'short',
  'char',
  'bool',
  'boolean',
  'byte',
  'float',
  'double',
  'const',
  'static',
  'volatile',
  'if',
  'else',
  'for',
  'while',
  'do',
  'switch',
  'case',
  'default',
  'break',
  'continue',
  'return',
  'struct',
  'class',
  'enum',
  'true',
  'false',
  'uint8_t',
  'uint16_t',
  'uint32_t',
  'int8_t',
  'int16_t',
  'int32_t',
  'word',
  'String',
  'sizeof',
  'new',
  'delete',
  'auto',
  'typedef',
  'nullptr',
  'public',
  'private',
};

const _constants = {
  'HIGH',
  'LOW',
  'INPUT',
  'OUTPUT',
  'INPUT_PULLUP',
  'LED_BUILTIN',
  'A0',
  'A1',
  'A2',
  'A3',
  'A4',
  'A5',
  'RISING',
  'FALLING',
  'CHANGE',
  'DEC',
  'HEX',
  'BIN',
  'PROGMEM',
  'F',
};

final _token = RegExp(
  r'(//.*$)|(/\*.*?\*/)|("(?:[^"\\]|\\.)*")|'
  r"('(?:[^'\\]|\\.)*')|"
  r'(^\s*#\w+)|(\b0x[0-9A-Fa-f]+\b|\b\d+(?:\.\d+)?[UuLlFf]*\b)|'
  r'(\b[A-Za-z_]\w*\b)',
);

/// One line of a sketch as coloured spans. [inComment] carries a block
/// comment across lines; the returned flag says whether one is still open.
(List<TextSpan>, bool) codeSpans(
  String line,
  CodeColors colors, {
  bool inComment = false,
}) {
  final spans = <TextSpan>[];
  var rest = line;
  var open = inComment;
  if (open) {
    final end = rest.indexOf('*/');
    if (end < 0) {
      return (
        [
          TextSpan(
            text: rest,
            style: TextStyle(color: colors.comment),
          ),
        ],
        true,
      );
    }
    spans.add(
      TextSpan(
        text: rest.substring(0, end + 2),
        style: TextStyle(color: colors.comment),
      ),
    );
    rest = rest.substring(end + 2);
    open = false;
  }
  final startComment = rest.indexOf('/*');
  String? tail;
  if (startComment >= 0 && !rest.substring(startComment).contains('*/')) {
    final before = rest.substring(0, startComment);
    if (!before.contains('//') && '"'.allMatches(before).length.isEven) {
      tail = rest.substring(startComment);
      rest = before;
      open = true;
    }
  }
  var at = 0;
  for (final m in _token.allMatches(rest)) {
    if (m.start > at) spans.add(TextSpan(text: rest.substring(at, m.start)));
    final text = m.group(0)!;
    final word = m.group(7);
    final followedByCall =
        word != null && RegExp(r'^\s*\(').hasMatch(rest.substring(m.end));
    final color = switch (m) {
      _ when m.group(1) != null || m.group(2) != null => colors.comment,
      _ when m.group(3) != null || m.group(4) != null => colors.string,
      _ when m.group(5) != null => colors.directive,
      _ when m.group(6) != null => colors.constant,
      _ when _keywords.contains(word) => colors.keyword,
      _ when _constants.contains(word) => colors.constant,
      _ when followedByCall => colors.call,
      _ => null,
    };
    spans.add(
      TextSpan(
        text: text,
        style: color == null ? null : TextStyle(color: color),
      ),
    );
    at = m.end;
  }
  if (at < rest.length) spans.add(TextSpan(text: rest.substring(at)));
  if (tail != null) {
    spans.add(
      TextSpan(
        text: tail,
        style: TextStyle(color: colors.comment),
      ),
    );
  }
  return (spans, open);
}

/// Where [block] sits in [source]: the 1-based number of each of its
/// lines, or null when it is not there as one run. Lines are compared with
/// the spaces at each end trimmed.
List<int>? codeBlockLines(String source, List<String> block) {
  final lines = [for (final l in source.split('\n')) l.trim()];
  final want = [for (final l in block) l.trim()];
  while (want.isNotEmpty && want.last.isEmpty) {
    want.removeLast();
  }
  if (want.isEmpty) return null;
  for (var at = 0; at + want.length <= lines.length; at++) {
    var i = 0;
    while (i < want.length && lines[at + i] == want[i]) {
      i++;
    }
    if (i == want.length) return [for (var k = 0; k < i; k++) at + k + 1];
  }
  return null;
}

/// The 1-based numbers of the lines of [source] that the code [blocks]
/// explain. A block found as one run marks its own lines only, so a line
/// such as `}` marks the brace that closes the explained code and no
/// other. A block that is not there as a run marks each of its lines that
/// appears once in the whole sketch.
Set<int> keyLineNumbers(String source, Iterable<List<String>> blocks) {
  final lines = [for (final l in source.split('\n')) l.trim()];
  final marked = <int>{};
  for (final block in blocks) {
    final run = codeBlockLines(source, block);
    if (run != null) {
      for (final (i, n) in run.indexed) {
        if (block[i].trim().isNotEmpty) marked.add(n);
      }
      continue;
    }
    for (final l in block) {
      final t = l.trim();
      if (t.isEmpty) continue;
      final at = [
        for (final (i, x) in lines.indexed)
          if (x == t) i + 1,
      ];
      if (at.length == 1) marked.add(at.single);
    }
  }
  return marked;
}

/// The code inside each ``` block of [markdown], line by line.
List<List<String>> codeBlocksIn(String markdown) {
  final out = <List<String>>[];
  List<String>? block;
  for (final line in markdown.split('\n')) {
    if (line.trimLeft().startsWith('```')) {
      if (block == null) {
        block = [];
      } else {
        out.add(block);
        block = null;
      }
      continue;
    }
    block?.add(line);
  }
  return out;
}

/// A whole sketch, read only: numbered lines, colour, and [highlight]
/// lines on the soft accent. [errorLine] is drawn in the error tone.
class SketchCodeView extends StatelessWidget {
  const SketchCodeView({
    super.key,
    required this.source,
    this.highlight = const {},
    this.errorLine,
    this.maxLines,
    this.firstLine = 1,
    this.numbered = true,
  });

  final String source;
  final Set<int> highlight;
  final int? errorLine;

  /// The number the first line shows: a piece of a sketch numbers its
  /// lines as the whole sketch does.
  final int firstLine;

  /// Whether the lines show their numbers. A piece that is not found in
  /// the sketch shows none, rather than numbers the sketch does not have.
  final bool numbered;

  /// Shows only this many lines, from the first, when set.
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final colors = CodeColors.of(context);
    final style = codeStyle(context);
    var lines = source.replaceAll('\r\n', '\n').split('\n');
    if (lines.isNotEmpty && lines.last.isEmpty) lines.removeLast();
    if (maxLines case final n? when lines.length > n) {
      lines = lines.take(n).toList();
    }
    final digits = '${lines.length + firstLine - 1}'.length;
    // The widest number as drawn, at the reader's text size, so a large
    // text setting never wraps a line number onto two rows.
    final painter = TextPainter(
      text: TextSpan(
        text: '8' * digits,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final gutter = painter.width.ceilToDouble() + 2;
    painter.dispose();
    var open = false;
    final rows = <Widget>[];
    for (final (i, line) in lines.indexed) {
      final n = i + firstLine;
      final (spans, stillOpen) = codeSpans(line, colors, inComment: open);
      open = stillOpen;
      final isError = n == errorLine;
      final isKey = highlight.contains(n);
      // A marked line carries a bar at its start as well as its tone, so
      // it reads on the dark theme, where the soft tones sit close to the
      // code's own surface.
      final bar = isError
          ? palette.bad
          : isKey
          ? palette.accent
          : null;
      rows.add(
        Container(
          key: isError
              ? ValueKey('code-error-line-$n')
              : isKey
              ? ValueKey('code-key-line-$n')
              : null,
          decoration: BoxDecoration(
            color: isError
                ? palette.badSoft
                : isKey
                ? palette.accentSoft
                : null,
            border: Border(
              left: BorderSide(
                color: bar ?? Colors.transparent,
                width: OmniSpace.xs,
              ),
            ),
          ),
          padding: const EdgeInsets.only(
            left: OmniSpace.xs,
            right: OmniSpace.sm,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (numbered) ...[
                SizedBox(
                  width: gutter,
                  child: Text(
                    '$n',
                    textAlign: TextAlign.right,
                    style: style.copyWith(color: palette.muted),
                  ),
                ),
                const SizedBox(width: OmniSpace.md),
              ],
              Expanded(
                child: Text.rich(
                  TextSpan(style: style, children: spans),
                  softWrap: true,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Container(
      key: const ValueKey('code-view'),
      decoration: OmniDepth.surface(
        color: palette.raised,
        radius: BorderRadius.circular(OmniRadii.field),
      ),
      padding: const EdgeInsets.symmetric(vertical: OmniSpace.md),
      child: Semantics(
        label: [
          'Sketch code, ${lines.length} lines',
          if (highlight.isNotEmpty) '${highlight.length} marked',
          if (errorLine != null) 'an error on line $errorLine',
        ].join(', '),
        child: SelectionArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: rows,
          ),
        ),
      ),
    );
  }
}

/// The editor's text, coloured as the learner types.
class SketchEditingController extends TextEditingController {
  SketchEditingController({super.text});

  CodeColors? colors;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final c = colors ?? CodeColors.of(context);
    final children = <TextSpan>[];
    var open = false;
    final lines = text.split('\n');
    for (final (i, line) in lines.indexed) {
      final (spans, stillOpen) = codeSpans(line, c, inComment: open);
      open = stillOpen;
      children.addAll(spans);
      if (i < lines.length - 1) children.add(const TextSpan(text: '\n'));
    }
    return TextSpan(style: style, children: children);
  }
}
