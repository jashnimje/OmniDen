/// A lesson section's markdown as the page shows it: paragraphs, lists,
/// small headings, code blocks coloured like the sketch, and **bold** and
/// `code` inside a line. Lessons use only these, as lessons/FORMAT.md says.
library;

import 'package:flutter/material.dart';

import 'package:omniden_engine/omniden_engine.dart' show isLessonSceneLine;

import '../design/design.dart';
import 'code_view.dart';
import 'illustrations/lesson_scene.dart';

/// [markdown] split at its `###` headings: the text before the first, then
/// each heading with its text.
List<({String? heading, String body})> markdownParts(String markdown) {
  final parts = <({String? heading, String body})>[];
  String? heading;
  final body = StringBuffer();
  var inCode = false;
  for (final line in markdown.split('\n')) {
    if (line.trimLeft().startsWith('```')) inCode = !inCode;
    // A scene line is a drawing in the text, not a heading.
    if (!inCode && line.startsWith('### ') && !isLessonSceneLine(line)) {
      parts.add((heading: heading, body: body.toString().trim()));
      body.clear();
      heading = line.substring(4).trim();
      continue;
    }
    body.writeln(line);
  }
  parts.add((heading: heading, body: body.toString().trim()));
  return [
    for (final p in parts)
      if (p.heading != null || p.body.isNotEmpty) p,
  ];
}

class LessonMarkdown extends StatelessWidget {
  const LessonMarkdown(this.markdown, {super.key, this.sketch, this.codeBlock});

  final String markdown;

  /// The whole sketch the code blocks come from: each block is then
  /// numbered as its lines are numbered in the sketch.
  final String? sketch;

  /// Wraps each code block, given its lines and its place among the
  /// blocks: the Code section makes a block a tap that lights what it does.
  final Widget Function(List<String> code, int index, Widget block)? codeBlock;

  @override
  Widget build(BuildContext context) {
    final blocks = <Widget>[];
    final para = <String>[];
    final list = <(bool, String)>[];
    final code = <String>[];
    var inCode = false;
    var scenes = 0;
    var codes = 0;

    void flushPara() {
      if (para.isEmpty) return;
      blocks.add(_Inline(para.join(' '), style: OmniText.body));
      para.clear();
    }

    void flushList() {
      if (list.isEmpty) return;
      blocks.add(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, (numbered, text)) in list.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: OmniSpace.xs),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 24,
                      child: Text(
                        numbered ? '${i + 1}.' : '•',
                        style: OmniText.body,
                      ),
                    ),
                    Expanded(child: _Inline(text, style: OmniText.body)),
                  ],
                ),
              ),
          ],
        ),
      );
      list.clear();
    }

    for (final raw in markdown.split('\n')) {
      final line = raw.trimRight();
      if (line.trimLeft().startsWith('```')) {
        if (inCode) {
          blocks.add(_wrap(code, codes++));
          code.clear();
        } else {
          flushPara();
          flushList();
        }
        inCode = !inCode;
        continue;
      }
      if (inCode) {
        code.add(raw);
        continue;
      }
      final bullet = RegExp(r'^\s*[-*] (.*)$').firstMatch(line);
      final number = RegExp(r'^\s*\d+\. (.*)$').firstMatch(line);
      if (line.isEmpty) {
        flushPara();
        flushList();
      } else if (isLessonSceneLine(line)) {
        flushPara();
        flushList();
        blocks.add(LessonSceneView(line: line.trim(), index: scenes++));
      } else if (line.startsWith('#')) {
        flushPara();
        flushList();
        blocks.add(
          Text(
            line.replaceFirst(RegExp(r'^#+\s*'), ''),
            style: OmniText.bodyStrong,
          ),
        );
      } else if (bullet != null || number != null) {
        flushPara();
        list.add((number != null, (bullet ?? number)!.group(1)!));
      } else if (list.isNotEmpty) {
        // A wrapped list item goes on with its text.
        final (n, t) = list.removeLast();
        list.add((n, '$t ${line.trim()}'));
      } else {
        para.add(line.trim());
      }
    }
    if (inCode && code.isNotEmpty) blocks.add(_wrap(code, codes++));
    flushPara();
    flushList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, b) in blocks.indexed) ...[
          if (i > 0) const SizedBox(height: OmniSpace.md),
          b,
        ],
      ],
    );
  }

  Widget _wrap(List<String> code, int index) {
    final b = _block(code);
    return codeBlock?.call(List.of(code), index, b) ?? b;
  }

  /// A code block, numbered from where it sits in [sketch].
  Widget _block(List<String> code) {
    final at = sketch == null ? null : codeBlockLines(sketch!, code);
    return SketchCodeView(
      source: code.join('\n'),
      firstLine: at?.first ?? 1,
      numbered: sketch == null || at != null,
    );
  }
}

/// One paragraph or list item, with **bold** and `code`.
class _Inline extends StatelessWidget {
  const _Inline(this.text, {required this.style});

  final String text;
  final TextStyle style;

  static final _marks = RegExp(r'\*\*(.+?)\*\*|`([^`]+)`');

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final spans = <InlineSpan>[];
    var at = 0;
    for (final m in _marks.allMatches(text)) {
      if (m.start > at) spans.add(TextSpan(text: text.substring(at, m.start)));
      if (m.group(1) case final bold?) {
        spans.add(
          TextSpan(
            text: bold,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        );
      } else {
        spans.add(
          TextSpan(
            text: m.group(2),
            style: codeStyle(context).copyWith(
              fontSize: style.fontSize,
              backgroundColor: palette.raised,
            ),
          ),
        );
      }
      at = m.end;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
    return Text.rich(TextSpan(style: style, children: spans));
  }
}
