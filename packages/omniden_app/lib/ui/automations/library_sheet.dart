import 'dart:async';

import 'package:flutter/material.dart';

import 'package:flutter/semantics.dart' show SemanticsService;

import 'package:omniden_engine/omniden_engine.dart' show clockWords;

import '../design/design.dart';

/// One thing the library offers: a step kind, a device action, a trigger.
/// [onTap] gets the library sheet's context and pops it with what it built.
class LibraryChoice {
  const LibraryChoice({
    required this.key,
    required this.title,
    required this.icon,
    required this.category,
    required this.onTap,
    this.subtitle,
    this.warning = false,
    this.keywords = '',
    this.searchOnly = false,
    this.quick = const [],
    this.example,
    this.unavailable,
  });

  /// One sentence of what it does, under its name: "like 7:00 on
  /// weekdays". Null takes the one its library keeps for its key.
  final String? example;

  /// Why this home cannot use it yet, and what to do. It stays listed,
  /// dimmed, and a tap says this (Decision 10).
  final String? unavailable;

  final String key;
  final String title;
  final String? subtitle;
  final IconData icon;
  final String category;
  final Future<void> Function(BuildContext context)? onTap;
  final bool warning;

  /// More words a search matches, beyond the title and subtitle.
  final String keywords;

  /// Shown only for a search that matches it, such as each device action.
  final bool searchOnly;

  /// One-tap picks on the row itself, such as a lamp's On and Off, so the
  /// common step needs no second sheet. The row's own tap still opens
  /// every choice.
  final List<LibraryQuick> quick;

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return !searchOnly;
    return [
      title,
      subtitle ?? '',
      keywords,
      category,
    ].any((s) => s.toLowerCase().contains(q));
  }
}

/// A one-tap pick on a library row: its short [label] ("On"), what a
/// screen reader says ([semanticLabel], "Turn Desk lamp on"), and what it
/// does with the library sheet's context.
class LibraryQuick {
  const LibraryQuick({
    required this.key,
    required this.label,
    required this.semanticLabel,
    required this.onTap,
  });

  final String key;
  final String label;
  final String semanticLabel;
  final Future<void> Function(BuildContext context) onTap;
}

/// Why a kind about people cannot be used yet, and what to do.
const noPeopleYet =
    "Nobody's phone says where they are yet. Set up Places and people in "
    'Settings first.';

/// Why a kind about devices cannot be used yet, and what to do.
const noDevicesYet =
    'No device here reports what it is doing yet. Add one, and its changes '
    'can start an automation.';

/// [text] with each time in it ("22:00") as this phone reads the time:
/// "10:00 PM" on a 12-hour clock.
String exampleClock(String text, {required bool hour12}) => hour12
    ? text.replaceAllMapped(
        RegExp(r'\b\d{1,2}:\d{2}\b'),
        (m) => clockWords(m[0], hour12: true),
      )
    : text;

/// The example under each kind of trigger, by its library key, so a
/// person picks by recognising a sentence.
const triggerExamples = {
  'pick-time': 'like 7:00 on weekdays',
  'pick-sun': 'like 30 minutes before sunset',
  'pick-interval': 'like every 15 minutes',
  'pick-manual': 'like a Goodnight button you tap',
  'pick-home': 'like when I get home',
  'pick-people': 'like when the last person leaves',
  'pick-tag': 'like when the tag by the door is scanned',
  'pick-house-mode': 'like when the mode changes to Away',
  'pick-timer-ends': 'like when the Pasta timer ends',
  'pick-mqtt': 'like when a sensor posts on home/door',
  'pick-webhook': 'like when another app calls the hub',
  'pick-engine-start': 'like after the phone restarts',
  'pick-phone-app': 'like when Maps opens',
  'pick-phone-notification': 'like when a delivery message arrives',
  'pick-phone-bluetooth': 'like when the car connects',
  'pick-phone-screen': 'like when the screen turns on',
  'pick-phone-dnd': 'like when Do Not Disturb turns on',
  'pick-phone-charging': 'like when the phone starts charging',
  'pick-device-changes': 'like when the hall door opens',
};

/// The example under each kind of condition, by its library key.
const conditionExamples = {
  'pick-presence': 'like only if I am home',
  'pick-people': 'like only if everyone is away',
  'pick-between': 'like only between 22:00 and 6:00',
  'pick-sun-window': 'like only after sunset',
  'pick-days': 'like only on weekends',
  'pick-variable': 'like only if Guests is on',
  'pick-msg': 'like only if the message says done',
  'pick-any-of': 'like if it is after 22:00 or nobody is home',
  'pick-all-of': 'like if it is dark and someone is home',
  'pick-not': 'like if nobody is home',
  'pick-device-state': 'like only if the hall door is open',
  'pick-house-mode': 'like only if the mode is Night',
};

/// The example under each kind of step, by its library key.
const stepExamples = {
  'pick-wait': 'like wait 5 minutes',
  'pick-wait-until': 'like wait until the door closes, for 10 minutes',
  'pick-if': 'like if it is dark, turn the porch light on',
  'pick-try': 'like try the TV, and tell me if it fails',
  'pick-repeat': 'like flash the lamp 3 times',
  'pick-foreach': 'like turn off every light in a list',
  'pick-together': 'like turn on the lamp and the TV at once',
  'pick-keep': 'like keep the fan on while it is hot',
  'pick-ask-choose': 'like ask Movie or Music, then do that',
  'pick-ask-input': 'like ask how long, then wait that long',
  'pick-notify': 'like tell me the door is open',
  'pick-http': 'like send the reading to a web page',
  'pick-fade': 'like dim the lamp over 10 minutes',
  'pick-publish': 'like post on at home/fan',
  'pick-get': 'like read the price from a web page',
  'pick-text': 'like join the name and the reading',
  'pick-math': 'like add 2 to the target',
  'pick-date': 'like the date a week from now',
  'pick-set': 'like set Guests to on',
  'pick-run': 'like run Movie time',
  'pick-timer': 'like start a 10 minute timer',
  'pick-foreach-room': 'like turn off the lights in every room',
  'pick-device-action': 'like turn the desk lamp on',
  'pick-house-mode': 'like change the mode to Away',
};

/// A quick pick at the top of the library: a device or step kind this
/// rule already uses.
class LibrarySuggestion {
  const LibrarySuggestion({
    required this.key,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String key;
  final String label;
  final IconData icon;
  final Future<void> Function(BuildContext context) onTap;
}

/// Opens the library as a sheet: a search field, the [suggestions], the
/// [categories] as chips that narrow the list, then the [choices] under
/// their categories. Typing searches every choice, including the ones
/// only a search shows, and the ones [more] loads the first time someone
/// types (the apps on a TV).
Future<T?> showLibrary<T>(
  BuildContext context, {
  required String title,
  required String hint,
  required List<String> categories,
  required List<LibraryChoice> choices,
  List<LibrarySuggestion> suggestions = const [],
  Future<List<LibraryChoice>> Function()? more,
  Map<String, String> examples = const {},
}) => showOmniSheet<T>(
  context,
  builder: (_) => _Library(
    title: title,
    hint: hint,
    categories: categories,
    choices: choices,
    suggestions: suggestions,
    more: more,
    examples: examples,
  ),
);

class _Library extends StatefulWidget {
  const _Library({
    required this.title,
    required this.hint,
    required this.categories,
    required this.choices,
    required this.suggestions,
    required this.more,
    required this.examples,
  });

  final String title;
  final String hint;
  final List<String> categories;
  final List<LibraryChoice> choices;
  final List<LibrarySuggestion> suggestions;
  final Future<List<LibraryChoice>> Function()? more;
  final Map<String, String> examples;

  @override
  State<_Library> createState() => _LibraryState();
}

class _LibraryState extends State<_Library> {
  var _query = '';
  String? _category;

  /// The dimmed kind last tapped, which shows why in place of its example.
  /// A message would sit behind the sheet.
  String? _why;
  Future<List<LibraryChoice>>? _more;

  void _search(String query) {
    setState(() {
      _query = query;
      if (query.trim().isNotEmpty) {
        _more ??= widget.more?.call().catchError((_) => <LibraryChoice>[]);
      }
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<LibraryChoice>>(
    future: _more,
    builder: (context, snap) {
      final all = [...widget.choices, ...?snap.data];
      final searching = _query.trim().isNotEmpty;
      final sections = [
        for (final cat in widget.categories)
          if (_category == null || _category == cat || searching)
            (
              cat,
              [
                // What this home can use first, then what it cannot yet.
                for (final c in all)
                  if (c.category == cat &&
                      c.unavailable == null &&
                      c.matches(_query))
                    c,
                for (final c in all)
                  if (c.category == cat &&
                      c.unavailable != null &&
                      c.matches(_query))
                    c,
              ],
            ),
      ].where((s) => s.$2.isNotEmpty).toList();
      // A suggestion named like a "Show only" chip (Wait) would show the
      // same word twice, so the chip alone keeps it.
      final chips = {for (final c in widget.categories) c.toLowerCase()};
      final suggestions = [
        for (final s in widget.suggestions)
          if (!chips.contains(s.label.trim().toLowerCase())) s,
      ];
      return SheetTemplate(
        title: widget.title,
        // Stays in view while the list scrolls under it.
        // The list shows first. The keyboard comes up when the field is
        // tapped.
        pinned: OmniSearchField(
          fieldKey: const ValueKey('picker-search'),
          hint: widget.hint,
          onChanged: _search,
        ),
        children: (context) => [
          if (!searching && suggestions.isNotEmpty) ...[
            const OmniSectionHeader('Suggestions'),
            Wrap(
              key: const ValueKey('library-suggestions'),
              spacing: OmniSpace.sm,
              runSpacing: OmniSpace.sm,
              children: [
                for (final s in suggestions)
                  OmniFilterChip(
                    key: ValueKey(s.key),
                    label: s.label,
                    icon: s.icon,
                    onTap: () => s.onTap(context),
                  ),
              ],
            ),
          ],
          if (!searching) ...[
            // Its own heading, so the filters do not read as more
            // suggestions.
            const OmniSectionHeader('Show only'),
            // One row that scrolls sideways, so the list starts right under it.
            SingleChildScrollView(
              key: const ValueKey('library-categories'),
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: OmniSpace.sm,
                children: [
                  for (final cat in widget.categories)
                    if (all.any((c) => c.category == cat && !c.searchOnly))
                      OmniFilterChip(
                        key: ValueKey('category-$cat'),
                        label: cat,
                        selected: _category == cat,
                        onTap: () => setState(
                          () => _category = _category == cat ? null : cat,
                        ),
                      ),
                ],
              ),
            ),
          ],
          if (sections.isEmpty &&
              snap.connectionState == ConnectionState.waiting)
            const OmniListSkeleton(rows: 3, label: 'Looking')
          else if (sections.isEmpty)
            const OmniEmptyState(
              icon: OmniIcons.search,
              title: 'Nothing matches',
              message: 'Try another word, or clear the search.',
              compact: true,
            ),
          for (final (title, choices) in sections) ...[
            OmniSectionHeader(title),
            for (final c in choices) _row(context, c, searching),
          ],
        ],
      );
    },
  );

  /// One kind's row. A kind this home cannot use yet stays dimmed and says
  /// why on a tap, and so does one that has nothing to open yet (no tags,
  /// no other automation), whose short hint is its reason.
  Widget _row(BuildContext context, LibraryChoice c, bool searching) {
    final why = c.unavailable ?? (c.onTap == null ? c.subtitle : null);
    return OmniListRow(
      key: ValueKey(c.key),
      icon: c.icon,
      title: c.title,
      // The example says what the kind does in one sentence, so
      // it stands in for the short hint where there is one.
      subtitle: _why == c.key
          ? why
          : switch (c.example ?? widget.examples[c.key]) {
              final String example => exampleClock(
                example,
                hour12: !MediaQuery.alwaysUse24HourFormatOf(context),
              ),
              null => c.subtitle,
            },
      subtitleLines: _why == c.key ? 4 : 2,
      enabled: why == null,
      chevron: why == null && c.onTap != null,
      iconForeground: c.warning ? OmniPalette.of(context).warn : null,
      trailing: c.warning
          ? Icon(
              OmniIcons.warning,
              color: OmniPalette.of(context).warn,
              size: OmniIconSize.control,
              semanticLabel: 'High risk',
            )
          : c.quick.isEmpty || searching
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final q in c.quick)
                  TextButton(
                    key: ValueKey(q.key),
                    onPressed: () => q.onTap(context),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(
                        OmniSpace.target,
                        OmniSpace.target,
                      ),
                      textStyle: OmniText.label,
                    ),
                    child: Text(q.label, semanticsLabel: q.semanticLabel),
                  ),
              ],
            ),
      // A kind this home cannot use yet says why, and what to do.
      onTap: why != null
          ? () {
              setState(() => _why = c.key);
              unawaited(
                SemanticsService.sendAnnouncement(
                  View.of(context),
                  why,
                  Directionality.of(context),
                ),
              );
            }
          : c.onTap == null
          ? null
          : () => c.onTap!(context),
    );
  }
}
