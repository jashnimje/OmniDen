import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// After an `await` a screen may be gone, so `setState`, a `Navigator`, any
/// use of `context` and any use of a widget's `ref` that follows one in the
/// same body needs a `mounted` (or `context.mounted`) check between them.
/// Riverpod throws "Using ref when a widget is about to or has been
/// unmounted is unsafe" for the last. The analyzer's
/// use_build_context_synchronously sees `context` passed to a function, but
/// not `setState` or `ref`, so this reads every async body in lib/ and
/// lists each use that has no check after the last await before it.
///
/// The fix for `ref` is to take what is needed before the await: a
/// notifier, a client, or the `ProviderContainer` (`containerOf(ref)`),
/// which outlives the screen, so a list is still read again after the
/// engine answers.
///
/// It reads source, not types: comments and strings are blanked first, a
/// nested async closure is read as a body of its own, and an await inside a
/// loop is read once, in order. A provider's `Ref` (a Notifier's, or a
/// provider closure's `(ref)`) is told apart by where it is, not by a list
/// of files, since 32 files in lib/ hold both providers and widgets.
void main() {
  test('no setState, Navigator, context or widget ref after an await '
      'without mounted', () {
    final hits = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      hits.addAll(usesAfterAwait(f.readAsStringSync(), f.path));
    }
    expect(hits, isEmpty, reason: hits.join('\n'));
  });

  group('the check itself', () {
    List<String> scan(String body) => usesAfterAwait(body, 'x.dart');

    test('finds a setState after an await', () {
      expect(
        scan('Future<void> f() async { await g(); setState(() {}); }'),
        hasLength(1),
      );
    });

    test('a mounted check in between clears it', () {
      expect(
        scan(
          'Future<void> f() async { await g(); if (!mounted) return; '
          'setState(() {}); Navigator.of(context).pop(); }',
        ),
        isEmpty,
      );
      expect(
        scan(
          'Future<void> f() async { await g(); '
          'if (context.mounted) Navigator.of(context).pop(); }',
        ),
        isEmpty,
      );
    });

    test('a use before the await is fine, and the next await counts', () {
      expect(
        scan(
          'Future<void> f() async { setState(() {}); await g(); '
          'if (!mounted) return; setState(() {}); await h(); '
          'ScaffoldMessenger.of(context).showSnackBar(x); }',
        ),
        hasLength(1),
      );
    });

    test('what is awaited may use context, what follows may not', () {
      expect(scan('Future<void> f() async { await go(context); }'), isEmpty);
      expect(
        scan(
          'Future<void> f() async { if (await ask(context)) { '
          'Navigator.of(context).pop(); } }',
        ),
        hasLength(2),
      );
    });

    test('a block that returns, and the cases of a switch, keep their wait '
        'to themselves', () {
      expect(
        scan(
          'Future<void> f() async { if (a) { await g(context); return; } '
          'final x = await h(context); if (!mounted) return; '
          'switch (x) { case 1: await i(context); case 2: '
          'await j(context); } }',
        ),
        isEmpty,
      );
      expect(
        scan(
          'Future<void> f() async { if (a) { await g(); } setState(() {}); }',
        ),
        hasLength(1),
      );
    });

    test('the branches of an if read apart, and their waits reach on', () {
      expect(
        scan(
          'Future<void> f(BuildContext context) async { if (a) { '
          'x = await g(context); } else if (b) { x = await h(context); } '
          'else { x = await i(context); } }',
        ),
        isEmpty,
      );
      expect(
        scan(
          'Future<void> f() async { if (a) { await g(); } else { } '
          'setState(() {}); }',
        ),
        hasLength(1),
      );
    });

    test('an async arrow runs later, and another object\'s context is not '
        'this one', () {
      expect(
        scan(
          'Future<void> f() async { await g(); '
          'add(onTap: (c) async => Navigator.of(c).pop()); '
          'final under = navigator.context; }',
        ),
        isEmpty,
      );
    });

    test('words in comments and strings do not count', () {
      expect(
        scan(
          "Future<void> f() async { await g(); // setState(\n"
          "final s = 'context.read'; }",
        ),
        isEmpty,
      );
    });

    test('a nested async closure is its own body', () {
      expect(
        scan(
          'Future<void> f() async { await g(); if (!mounted) return; '
          'run(() async { await h(); setState(() {}); }); }',
        ),
        hasLength(1),
      );
    });

    test("finds a widget's ref after an await, read, invalidate or passed "
        'on', () {
      expect(
        scan(
          'Future<void> f(WidgetRef ref) async { await g(); '
          'ref.invalidate(p); }',
        ),
        ['x.dart:1 ref'],
      );
      expect(
        scan(
          'Future<void> f(WidgetRef ref) async { await g(); '
          'await callEngine(ref, c); }',
        ),
        ['x.dart:1 ref'],
      );
      expect(
        scan(
          'Future<void> f(WidgetRef ref) async { await g(); await ref\n'
          '    .read(p.notifier)\n    .refresh(); }',
        ),
        ['x.dart:1 ref'],
      );
    });

    test('ref before the await, in what is awaited, or after a mounted '
        'check is fine', () {
      expect(
        scan(
          'Future<void> f(WidgetRef ref) async { final c = containerOf(ref); '
          'await ref.read(api).save(); c.invalidate(p); }',
        ),
        isEmpty,
      );
      expect(
        scan(
          'Future<void> f(BuildContext context, WidgetRef ref) async { '
          'await g(); if (!context.mounted) return; ref.invalidate(p); }',
        ),
        isEmpty,
      );
      expect(
        scan(
          'Future<void> f(WidgetRef ref) async { await g(); '
          'if (!ref.context.mounted) return; ref.invalidate(p); }',
        ),
        isEmpty,
      );
    });

    test("a provider's Ref lives as long as its provider", () {
      expect(
        scan(
          'class N extends AsyncNotifier<int> { Future<void> f() async { '
          'await g(); ref.invalidate(p); } }',
        ),
        isEmpty,
      );
      expect(
        scan(
          'final p = FutureProvider<int>((ref) async { await g(); '
          'return ref.read(q); });',
        ),
        isEmpty,
      );
      expect(
        scan(
          'Future<Json> _call(Ref ref, String c) async { await g(); '
          'ref.invalidate(p); return {}; }',
        ),
        isEmpty,
      );
      // A widget in the same file is still read.
      expect(
        scan(
          'final p = Provider<int>((ref) => 1); '
          'Future<void> f(WidgetRef ref) async { await g(); '
          'ref.invalidate(p); }',
        ),
        hasLength(1),
      );
    });

    test("a message's Undo is tapped later, when the screen may be gone", () {
      expect(
        scan(
          "void f(WidgetRef ref) { showMessage('Saved', action: 'Undo', "
          'onAction: () => ref.invalidate(p)); }',
        ),
        ['x.dart:1 ref in a message action'],
      );
      expect(
        scan(
          'void f(WidgetRef ref) { final c = containerOf(ref); '
          "showMessage('Saved', action: 'Undo', "
          'onAction: () => c.invalidate(p)); }',
        ),
        isEmpty,
      );
    });

    test('a private method that reads ref first, called after an await, '
        'reads ref there', () {
      const load =
          'Future<void> _load() async { final r = await ref.read(api).get(); '
          'if (!mounted) return; setState(() {}); } ';
      expect(
        scan('${load}Future<void> f() async { await g(); await _load(); }'),
        ['x.dart:1 _load() reads ref'],
      );
      expect(
        scan(
          '${load}Future<void> f() async { await g(); '
          'if (mounted) await _load(); }',
        ),
        isEmpty,
      );
      // One that checks mounted before it reads ref is safe to call.
      expect(
        scan(
          'Future<void> _safe() async { if (!mounted) return; '
          'ref.invalidate(p); } '
          'Future<void> f() async { await g(); await _safe(); }',
        ),
        isEmpty,
      );
    });
  });
}

/// Each use in [source] of `setState(`, `Navigator.`, `context` or a
/// widget's `ref` that follows an await in the same async body with no
/// `mounted` between, as `path:line use`. A widget's `ref` in the action of
/// a message counts too: Undo or Try again is tapped seconds later, when
/// the screen that showed it may be gone.
List<String> usesAfterAwait(String source, String path) {
  final text = _blank(source);
  final hits = <String>[];
  final providers = _providerRefSpans(text);
  bool inProvider(int at) => providers.any((s) => s.$1 <= at && at < s.$2);
  final helpers = _refHelpers(text, inProvider);
  final token = helpers.isEmpty
      ? _token
      : RegExp('${_token.pattern}|(?<![\\w\$.])(${helpers.join('|')})\\s*\\(');
  final start = RegExp(r'\basync\*?\s*\{');
  for (final m in start.allMatches(text)) {
    final open = m.end - 1;
    final close = _closing(text, open);
    if (close < 0) continue;
    _scanBody(
      text,
      open + 1,
      close,
      path,
      hits,
      token: token,
      providerRef: inProvider(m.start),
    );
  }
  final message = RegExp(r'\b(showMessage|showUndo)\s*\(');
  for (final m in message.allMatches(text)) {
    final end = _closing(text, m.end - 1, '(', ')');
    if (end < 0) continue;
    final action = RegExp(r'\bonAction\s*:')
        .allMatches(text, m.end)
        .firstOrNull;
    if (action == null || action.start >= end) continue;
    final from = action.end;
    final to = _expressionEnd(text, from, end);
    for (final r in RegExp(_ref).allMatches(text.substring(from, to))) {
      if (inProvider(from + r.start)) continue;
      hits.add('$path:${_line(text, from + r.start)} ref in a message action');
    }
  }
  return hits;
}

/// A use of `ref`: any but `ref.mounted`, `ref.context.mounted`, the label
/// of a `ref:` argument, a parameter's name and another object's `ref`.
/// Passing `ref` to a helper counts, since the helper reads it later.
const _ref =
    r'(?<!Ref\s)(?<![\w$.])ref\b(?!\s*\.\s*(context\s*\.\s*)?mounted\b)'
    r'(?!\s*:)(?!\s*\)\s*(async\b|=>|\{))(?!\s*,\s*\w+\s*\)\s*(async\b|=>|\{))';

/// The words that matter: a nested async body, an await, a mounted check,
/// the uses, and what decides where a wait reaches: blocks, a block left
/// by `return` or `throw`, and a switch's next `case`. A use of `context`
/// is any but `context.mounted`, the label of a `context:` argument, and a
/// closure's own `context` parameter. A use of `ref` is as [_ref] has it.
final _token = RegExp(
  r'\basync\*?\s*(\{|=>)|\bawait\b|\bmounted\b|\bsetState\s*\(|'
  r'\bNavigator\s*\.|'
  r'(?<!BuildContext\s)(?<!\.)\bcontext\b(?!\s*\.\s*mounted\b)(?!\s*:)'
  r'(?!\s*\)\s*(=>|\{))(?!\s*,\s*\w+\s*\)\s*(=>|\{))|'
  '$_ref|'
  r'[{}]|\breturn\b|\bthrow\b|\bcase\b|\bdefault\s*:',
);

const _uses = ['setState', 'Navigator', 'context', 'ref'];

/// Where `ref` is a provider's `Ref`, not a widget's: the body of a class
/// that extends `Notifier` or `AsyncNotifier`, whose `ref` is always the
/// provider's live one, and a function or closure that takes `ref` as a
/// provider `Ref`, such as `(ref) async { ... }` or `_call(Ref ref, ...)`.
/// A provider's `Ref` lives as long as the provider, and a build it
/// outlived is thrown away, so the scan leaves those uses to review.
List<(int, int)> _providerRefSpans(String text) {
  final spans = <(int, int)>[];
  final notifier = RegExp(
    r'\bclass\s+\w+[^{]*?\bextends\s+(Async|Stream)?Notifier\s*<',
  );
  for (final m in notifier.allMatches(text)) {
    final open = text.indexOf('{', m.end);
    final close = open < 0 ? -1 : _closing(text, open);
    if (close > 0) spans.add((open, close));
  }
  final takesRef = RegExp(
    r'(?<!\b(if|while|switch|for|catch)\s*)'
    r'\(\s*(Ref\s+)?ref(\s*,\s*[\w<>?, ]+)?\s*,?\s*\)\s*(async\*?\s*)?(\{|=>)',
  );
  for (final m in takesRef.allMatches(text)) {
    if (m[0]!.endsWith('{')) {
      final close = _closing(text, m.end - 1);
      if (close > 0) spans.add((m.start, close));
    } else {
      spans.add((m.start, _expressionEnd(text, m.end, text.length)));
    }
  }
  return spans;
}

/// The private methods in [text] that read a widget's `ref` before any
/// `mounted` check and do not take `ref` as a parameter, such as a
/// screen's `_load()`. Calling one after an await reads `ref` after the
/// await, as surely as writing `ref.read` there.
List<String> _refHelpers(String text, bool Function(int) inProvider) {
  final names = <String>{};
  final declaration = RegExp(r'(?<![\w$.])(_\w+)\s*(<[^(){};]*>)?\s*\(');
  for (final m in declaration.allMatches(text)) {
    if (inProvider(m.start)) continue;
    final close = _closing(text, m.end - 1, '(', ')');
    if (close < 0) continue;
    if (RegExp(r'\bref\b').hasMatch(text.substring(m.end, close))) continue;
    final body = RegExp(r'\s*(async\*?\s*)?(\{|=>)')
        .matchAsPrefix(text, close + 1);
    if (body == null) continue;
    final end = body[2] == '{'
        ? _closing(text, body.end - 1)
        : _expressionEnd(text, body.end, text.length);
    if (end < 0) continue;
    final inside = text.substring(body.end, end);
    final ref = RegExp(_ref).firstMatch(inside);
    if (ref == null) continue;
    final mounted = RegExp(r'\bmounted\b').firstMatch(inside);
    if (mounted == null || ref.start < mounted.start) names.add(m[1]!);
  }
  return names.toList();
}

void _scanBody(
  String text,
  int from,
  int to,
  String path,
  List<String> out, {
  required RegExp token,
  bool providerRef = false,
}) {
  // Where the screen may be gone from: the end of the last awaited
  // expression with no mounted check after it, or null.
  int? gap;
  // For each open block, the gap when it opened and whether it was left by
  // a return or a throw after a wait inside it.
  // The branches of an if read apart: each `else` starts from the gap
  // before the `if`, and after the last branch the wait of any branch
  // reaches on. [carry] is the gap the branches so far leave.
  final blocks = <({int? before, bool left, int? carry})>[
    (before: null, left: false, carry: null),
  ];
  int? carry;
  var i = from;
  while (i < to) {
    final m = _next(token, text, i, to);
    if (m == null) break;
    final word = m[0]!;
    i = m.end;
    if (word.startsWith('async')) {
      // A nested async body is read on its own, and an async arrow's
      // expression runs later, when it is called.
      if (word.endsWith('=>')) {
        i = _expressionEnd(text, m.end, to);
      } else {
        final close = _closing(text, m.end - 1);
        i = close < 0 ? to : close + 1;
      }
      continue;
    }
    switch (word) {
      case '{':
        blocks.add((before: gap, left: false, carry: carry));
        carry = null;
      case '}':
        if (blocks.length == 1) break;
        final b = blocks.removeLast();
        // A block that returned does not carry its wait on.
        final after = b.left ? b.before : gap;
        final reached = after ?? b.carry;
        if (_elseFollows(text, m.end, to)) {
          carry = reached;
          gap = b.before;
        } else {
          gap = reached;
        }
      case 'return' || 'throw':
        if (gap != blocks.last.before) {
          final b = blocks.last;
          blocks.last = (before: b.before, left: true, carry: b.carry);
        }
      case 'await':
        // What is awaited is worked out before the wait: `await go(context)`
        // reads context while the screen is there.
        gap ??= _expressionEnd(text, m.end, to);
      case 'mounted':
        gap = null;
      case _ when word == 'case' || word.startsWith('default'):
        // A switch's cases do not run on into each other.
        if (_startsStatement(text, m.start)) gap = blocks.last.before;
      case _ when gap != null && m.start >= gap:
        final helper = word.startsWith('_');
        final use = helper
            ? '${word.replaceAll(RegExp(r'[\s(]'), '')}() reads ref'
            : _uses.firstWhere(word.startsWith, orElse: () => word);
        if ((use == 'ref' || helper) && providerRef) break;
        out.add('$path:${_line(text, m.start)} $use');
    }
  }
}

/// Whether `else` comes next after [at].
bool _elseFollows(String text, int at, int to) =>
    RegExp(r'\s*else\b').matchAsPrefix(text.substring(at, to)) != null;

/// Whether [at] starts a statement: what comes before it is `;`, `{`, `}`
/// or a case's `:`, not a pattern in an `if (x case ...)`.
bool _startsStatement(String text, int at) {
  var i = at - 1;
  while (i >= 0 && text[i].trim().isEmpty) {
    i--;
  }
  return i < 0 || ';{}:'.contains(text[i]);
}

/// Where the expression that starts at [from] ends: the `;` or `,` that
/// closes it, or the bracket that closes what holds it.
int _expressionEnd(String text, int from, int to) {
  var depth = 0;
  for (var i = from; i < to; i++) {
    switch (text[i]) {
      case '(' || '[' || '{':
        depth++;
      case ')' || ']' || '}':
        if (depth == 0) return i;
        depth--;
      case ';' || ',' when depth == 0:
        return i;
    }
  }
  return to;
}

Match? _next(RegExp token, String text, int from, int to) {
  for (final m in token.allMatches(text, from)) {
    return m.start < to ? m : null;
  }
  return null;
}

int _line(String text, int at) =>
    '\n'.allMatches(text.substring(0, at)).length + 1;

/// The index of the bracket that closes the one at [open], a brace unless
/// [left] and [right] say otherwise, or -1.
int _closing(String text, int open, [String left = '{', String right = '}']) {
  var depth = 0;
  for (var i = open; i < text.length; i++) {
    final c = text[i];
    if (c == left) depth++;
    if (c == right) {
      depth--;
      if (depth == 0) return i;
    }
  }
  return -1;
}

/// [source] with comments and the text of strings turned into spaces, so
/// their words and braces do not count. Line breaks stay, so lines still
/// match. Interpolations are blanked with their string.
String _blank(String source) {
  final out = StringBuffer();
  var i = 0;
  final n = source.length;
  while (i < n) {
    final c = source[i];
    final next = i + 1 < n ? source[i + 1] : '';
    if (c == '/' && next == '/') {
      while (i < n && source[i] != '\n') {
        out.write(' ');
        i++;
      }
      continue;
    }
    if (c == '/' && next == '*') {
      var depth = 0;
      while (i < n) {
        if (source.startsWith('/*', i)) {
          depth++;
          out.write('  ');
          i += 2;
        } else if (source.startsWith('*/', i)) {
          depth--;
          out.write('  ');
          i += 2;
          if (depth == 0) break;
        } else {
          out.write(source[i] == '\n' ? '\n' : ' ');
          i++;
        }
      }
      continue;
    }
    if (c == "'" || c == '"') {
      final raw = i > 0 && source[i - 1] == 'r';
      final triple = source.startsWith(c * 3, i);
      final quote = triple ? c * 3 : c;
      out.write(' ' * quote.length);
      i += quote.length;
      var depth = 0;
      while (i < n) {
        if (!raw && source[i] == r'\') {
          out.write('  ');
          i += 2;
          continue;
        }
        if (!raw && source.startsWith(r'${', i)) {
          depth++;
          out.write('  ');
          i += 2;
          continue;
        }
        if (depth > 0 && source[i] == '}') {
          depth--;
          out.write(' ');
          i++;
          continue;
        }
        if (depth == 0 && source.startsWith(quote, i)) {
          out.write(' ' * quote.length);
          i += quote.length;
          break;
        }
        out.write(source[i] == '\n' ? '\n' : ' ');
        i++;
      }
      continue;
    }
    out.write(c);
    i++;
  }
  return out.toString();
}
