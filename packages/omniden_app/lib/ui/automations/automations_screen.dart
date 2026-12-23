import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/engine_calls.dart';
import '../../api/rule_calls.dart';
import '../../state/clock.dart' show hour12Provider;
import '../../state/hub_mode.dart' show hubLinkProvider;
import '../../state/providers.dart';
import '../../state/removal.dart';
import '../design/design.dart';
import '../home/home_extras.dart' show draftsProvider;
import '../help/screen_help.dart';
import '../home/suggestion_card.dart' show suggestionsProvider;
import '../settings/settings_screen.dart' show engineStatusProvider;
import '../settings/variables_page.dart' show VariablesPage;
import 'automation_insights.dart' show AutomationConflictChip;
import 'automation_page.dart';
import 'automations_state.dart';
import 'more_pages.dart';
import 'capture_scene.dart' show CaptureSceneAction;
import 'card_look.dart';
import 'new_automation.dart';
import 'next_run_line.dart';
import 'removed_page.dart' show openRecentlyRemoved;
import 'review_page.dart';
import 'rule_editor.dart' show openRuleEditor;
import 'scenes.dart' show automationIconFor, openSceneEditor, runScene;
import 'test_run.dart';
import 'type_it_page.dart' show openTypeIt;

/// The three views of the list. The ones off, the quick links and the
/// ones that need you are found by searching for those words.
enum AutomationFilter { all, rules, scenes }

/// 2.1: rules and links, then scenes, each a group of rows. Agent-made
/// ones waiting for review are flagged at the top. The More group at the
/// end opens Home helpers, Saved values, Ideas for you and Recently
/// removed, each on a page of its own, and Help is in the header's More
/// menu.
class AutomationsScreen extends ConsumerStatefulWidget {
  const AutomationsScreen({super.key});

  @override
  ConsumerState<AutomationsScreen> createState() => _AutomationsScreenState();
}

class _AutomationsScreenState extends ConsumerState<AutomationsScreen> {
  var _filter = AutomationFilter.all;
  var _searching = false;
  final _query = TextEditingController();

  /// Rows swiped away to be removed, hidden until Undo brings them back.
  final _removing = <String>{};

  /// Of [_removing], the ones the list no longer has. One that comes back
  /// (Restore on Recently removed) shows again.
  final _gone = <String>{};

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  /// Keeps [_removing] in step with the list: a swiped id leaves it once
  /// the list has dropped it and then has it again.
  void _track(List<AutomationSummary> all) {
    if (_removing.isEmpty) return;
    final ids = {for (final a in all) a.id};
    final back = {
      for (final id in _gone)
        if (ids.contains(id)) id,
    };
    _gone
      ..addAll(_removing.where((id) => !ids.contains(id)))
      ..removeAll(back);
    if (back.isNotEmpty) setState(() => _removing.removeAll(back));
  }

  /// Whether [a] belongs under the filter [f], before any search.
  static bool _inFilter(AutomationSummary a, AutomationFilter f) => switch (f) {
    AutomationFilter.all => true,
    AutomationFilter.rules => !a.isScene,
    AutomationFilter.scenes => a.isScene,
  };

  /// Whether [a] matches the search [q]: its name, its sentence, or one of
  /// the words that used to be filters ("off", "link", "needs you").
  static bool _matches(AutomationSummary a, String q) {
    if (q.isEmpty) return true;
    // A word that used to be a filter keeps meaning that filter.
    final off = !a.enabled || a.needsApproval;
    final word = switch (q) {
      'off' || 'turned off' => off,
      'link' || 'links' || 'quick link' || 'quick links' => a.isLink,
      'needs you' || 'review' => a.needsYou,
      _ => null,
    };
    return word ??
        (a.name.toLowerCase().contains(q) ||
            a.sentence.any((p) => p.text.toLowerCase().contains(q)));
  }

  String get _q => _query.text.trim().toLowerCase();

  bool _shows(AutomationSummary a) =>
      !_removing.contains(a.id) && _inFilter(a, _filter) && _matches(a, _q);

  /// Opens the search with [words] in it.
  void _search(String words) => setState(() {
    _searching = true;
    _filter = AutomationFilter.all;
    _query.text = words;
  });

  @override
  Widget build(BuildContext context) {
    ref.listen(automationsProvider, (_, next) {
      if (next.value case final all?) _track(all);
    });
    final async = ref.watch(automationsProvider);
    // Asked with the list, so the drafts are there when it shows.
    ref.watch(draftsProvider);
    final all = async.value ?? const <AutomationSummary>[];
    final error = async.error;
    return TabPage.custom(
      title: 'Automations',
      subtitle: automationsStopped(ref)
          ? 'Stopped. Start them from the banner above.'
          : null,
      actions: [
        OmniIconAction(
          key: const ValueKey('automations-search'),
          icon: _searching ? OmniIcons.close : OmniIcons.search,
          label: _searching ? 'Close search' : 'Search automations',
          onPressed: () => setState(() {
            _searching = !_searching;
            if (!_searching) _query.clear();
          }),
        ),
        PopupMenuButton<_AutomationsMore>(
          key: const ValueKey('automations-menu'),
          tooltip: 'More',
          icon: Icon(OmniIcons.more, color: OmniPalette.of(context).muted),
          onSelected: (choice) => switch (choice) {
            _AutomationsMore.help => showScreenHelp(
              context,
              HelpScreen.automations,
            ),
          },
          itemBuilder: (_) => const [
            PopupMenuItem(
              key: ValueKey('automations-menu-help'),
              value: _AutomationsMore.help,
              child: Text('Help'),
            ),
          ],
        ),
      ],
      // The switch shows even with nothing saved, so Scenes can always be
      // found here.
      filters: OmniWidth.of(context).twoPanes
          ? null
          : OmniFlow(children: _filters()),
      state: OmniLoad.of(
        async,
        onRetry: () => ref.read(automationsProvider.notifier).retry(),
        error:
            error is AutomationsUnavailable &&
                error.failure.type != 'unreachable'
            ? 'The automations did not load: ${error.failure.message}'
            : 'Omni Den did not answer, so the automations cannot show. It '
                  'may still be starting. Try again in a moment.',
      ),
      body: (context, padding) => !OmniWidth.of(context).twoPanes
          ? _list(all, padding)
          : OmniTwoPanes(
              list: _list(all, padding.copyWith(left: 0, right: 0)),
              placeholder: const OmniEmptyState(
                icon: OmniIcons.automations,
                title: 'Choose an automation',
                message: 'It opens here, beside the list.',
              ),
            ),
    );
  }

  /// The search field (while searching) and All, Rules and Scenes: pinned
  /// above the list, or at its top beside a detail pane.
  List<Widget> _filters() => [
    if (_searching)
      OmniSearchField(
        fieldKey: const ValueKey('automations-query'),
        controller: _query,
        autofocus: _query.text.isEmpty,
        hint: 'Search, or type off, link or needs you',
        onChanged: (_) => setState(() {}),
      ),
    OmniSegmented<AutomationFilter>(
      key: const ValueKey('automation-filters'),
      segments: const [
        OmniSegment(AutomationFilter.all, 'All'),
        OmniSegment(AutomationFilter.rules, 'Rules'),
        OmniSegment(AutomationFilter.scenes, 'Scenes'),
      ],
      selected: _filter,
      onChanged: (f) => setState(() => _filter = f),
    ),
  ];

  /// The list, built under its own context so on a wide window what a
  /// card opens shows beside it (OmniTwoPanes).
  Widget _list(List<AutomationSummary> all, EdgeInsets padding) =>
      Builder(builder: (context) => _listIn(context, all, padding));

  Widget _listIn(
    BuildContext context,
    List<AutomationSummary> all,
    EdgeInsets padding,
  ) {
    final waiting = [
      for (final a in all)
        if (a.needsApproval && !a.isScene) a,
    ];
    // Rules and links first, then the scenes, as All has always read.
    final shown = [
      for (final a in all)
        if (!a.isScene && _shows(a)) a,
      for (final a in all)
        if (a.isScene && _shows(a)) a,
    ];
    final scenes = all.where((a) => a.isScene).length;
    final plain = _filter == AutomationFilter.all && !_searching;
    final drafts = ref.watch(draftsProvider).value ?? const <Json>[];
    return RefreshIndicator(
      onRefresh: () => ref.read(automationsProvider.notifier).refresh(),
      child: ListView(
        key: const ValueKey('automations-list'),
        padding: padding,
        children: omniFlow(context, [
          if (OmniWidth.of(context).twoPanes) ..._filters(),
          if (waiting.length == 1)
            OmniBanner.warning(
              'An agent made "${waiting.single.name}". Review before it can run.',
              key: const ValueKey('needs-review'),
              actionLabel: 'Review',
              onAction: () => _push(context, ReviewPage(id: waiting.single.id)),
            )
          else if (waiting.length > 1)
            OmniBanner.warning(
              'An agent made ${waiting.length} automations. Review them before '
              'they can run.',
              key: const ValueKey('needs-review'),
              actionLabel: 'Show them',
              onAction: () => _search('needs you'),
            ),
          // Automations left with changes and kept as drafts. They never
          // run until they are saved for real.
          if (plain && drafts.isNotEmpty)
            OmniSection(
              title: 'Drafts',
              children: [
                OmniListGroup(
                  children: [
                    for (final d in drafts)
                      OmniListRow(
                        key: ValueKey('draft-${d['id']}'),
                        icon: OmniIcons.edit,
                        title: '${d['name']}',
                        subtitle: 'Draft. It never runs until you save it',
                        chevron: true,
                        onTap: () => openRuleEditor(
                          context,
                          id: d['editing'] as String?,
                          spec: Map<String, Object?>.from(d['spec'] as Map),
                          draftId: '${d['id']}',
                        ),
                      ),
                  ],
                ),
              ],
            ),
          if (shown.isEmpty)
            if (all.isEmpty && plain)
              const _NothingYet()
            else if (_filter == AutomationFilter.scenes && scenes == 0)
              OmniEmptyState(
                key: const ValueKey('scenes-empty'),
                icon: OmniIcons.scene,
                title: 'No scenes yet',
                message:
                    'A scene sets several things at once, like Movie: lamp '
                    '20%, TV on.',
                compact: true,
                // Saving how things are now is the quick way to a scene.
                action: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OmniButton(
                      key: const ValueKey('scenes-filter-new'),
                      label: 'New scene',
                      icon: OmniIcons.add,
                      expand: false,
                      onPressed: () => openSceneEditor(context),
                    ),
                    const SizedBox(height: OmniSpace.sm),
                    const CaptureSceneAction(),
                  ],
                ),
              )
            else if (_filter == AutomationFilter.rules && _q.isEmpty)
              OmniEmptyState(
                key: const ValueKey('filter-empty'),
                icon: OmniIcons.automations,
                title: 'No rules yet.',
                compact: true,
                action: OmniButton(
                  key: const ValueKey('rules-filter-new'),
                  label: 'New automation',
                  icon: OmniIcons.add,
                  expand: false,
                  onPressed: () => openNewAutomation(context),
                ),
              )
            else
              OmniEmptyState(
                key: const ValueKey('filter-empty'),
                icon: OmniIcons.search,
                title: switch (_q) {
                  'off' => 'Every automation is on.',
                  'needs you' =>
                    'Nothing needs you. Every automation is approved '
                        'and its last run worked.',
                  'link' || 'quick links' => 'No quick links yet.',
                  _ => 'Nothing matches "${_query.text.trim()}".',
                },
                compact: true,
              ),
          // Rules and links, then the scenes, each a group of rows.
          for (final (title, group) in [
            (
              'Rules',
              [
                for (final a in shown)
                  if (!a.isScene) a,
              ],
            ),
            (
              'Scenes',
              [
                for (final a in shown)
                  if (a.isScene) a,
              ],
            ),
          ])
            if (group.isNotEmpty)
              OmniSection(
                key: ValueKey('automations-${title.toLowerCase()}'),
                title: title,
                count: '${group.length}',
                children: [
                  OmniListGroup(
                    children: [for (final a in group) _card(context, a)],
                  ),
                  if (title == 'Scenes' && _filter == AutomationFilter.scenes)
                    const Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: CaptureSceneAction(),
                    ),
                ],
              ),
          // The ways to find more: one group under the rows, each row a
          // page of its own.
          if (plain)
            OmniSection(
              key: const ValueKey('automations-more'),
              title: 'More',
              children: [_more(context)],
            ),
        ]),
      ),
    );
  }

  Widget _card(BuildContext context, AutomationSummary a) {
    final open = a.isScene && !a.needsApproval
        ? () => openSceneEditor(context, id: a.id)
        : () => _push(context, AutomationPage(id: a.id, summary: a));
    final card = AutomationCard(
      automation: a,
      onOpen: open,
      onLongPress: () => _hold(context, a, open),
    );
    return a.isScene ? card : _swipeable(a, card);
  }

  /// A hold on a card, as on a Home tile: its quick control (on or off, or
  /// Run for a scene), Open and Remove, each also on its page.
  Future<void> _hold(
    BuildContext context,
    AutomationSummary a,
    VoidCallback open,
  ) => showOmniSheet<void>(
    context,
    builder: (sheet) {
      void then(VoidCallback act) {
        Navigator.of(sheet).pop();
        act();
      }

      final on = a.enabled && !a.needsApproval;
      return SheetTemplate(
        key: ValueKey('hold-${a.id}'),
        title: a.name,
        subtitle: _AutomationCardState.whenLine(a),
        children: (_) => [
          OmniListGroup(
            children: [
              if (a.isScene && !a.needsApproval)
                OmniListRow(
                  key: ValueKey('hold-run-${a.id}'),
                  icon: OmniIcons.play,
                  title: 'Run it now',
                  onTap: () => then(() => runScene(ref, a.id, a.name)),
                )
              else if (!a.isScene && !a.needsApproval)
                OmniListRow(
                  key: ValueKey('hold-toggle-${a.id}'),
                  icon: OmniIcons.power,
                  title: on ? 'Turn it off' : 'Turn it on',
                  onTap: () => then(() => _setEnabled(a, !on)),
                ),
              OmniListRow(
                key: ValueKey('hold-open-${a.id}'),
                icon: a.isScene ? OmniIcons.edit : OmniIcons.automations,
                title: a.isScene && !a.needsApproval ? 'Edit' : 'Open',
                chevron: true,
                onTap: () => then(open),
              ),
              OmniListRow(
                key: ValueKey('hold-remove-${a.id}'),
                icon: OmniIcons.delete,
                title: 'Remove',
                subtitle:
                    'You can undo it, or put it back from Recently '
                    'removed',
                divider: false,
                onTap: () =>
                    then(() => a.isScene ? _removeScene(a) : _remove(a)),
              ),
            ],
          ),
        ],
      );
    },
  );

  /// Removes the scene [a] at once, with Undo.
  Future<void> _removeScene(AutomationSummary a) {
    final automations = ref.read(automationsProvider.notifier);
    return removeWithUndo(
      ref,
      command: EngineCalls.sceneRemove,
      args: {'id': a.id},
      what: a.name,
      after: automations.refresh,
      orUndo: (command: RuleCalls.unremove, args: {'id': a.id}),
    );
  }

  Future<void> _push(BuildContext context, Widget page) =>
      Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));

  /// [card] with its swipes: right turns it off or on, left removes it.
  /// Both offer Undo, and a screen reader gets the same two as actions.
  Widget _swipeable(AutomationSummary a, Widget card) {
    final on = a.enabled && !a.needsApproval;
    final toggle = on ? 'Turn off' : 'Turn on';
    return Semantics(
      customSemanticsActions: {
        if (!a.needsApproval)
          CustomSemanticsAction(label: toggle): () => _setEnabled(a, !on),
        const CustomSemanticsAction(label: 'Remove'): () => _remove(a),
      },
      child: Dismissible(
        key: ValueKey('swipe-${a.id}'),
        // Not loaded until approved, so there is nothing to turn on yet.
        direction: a.needsApproval
            ? DismissDirection.endToStart
            : DismissDirection.horizontal,
        background: _SwipeBackground(
          icon: OmniIcons.power,
          label: toggle,
          color: OmniPalette.of(context).accent,
          start: true,
        ),
        secondaryBackground: _SwipeBackground(
          icon: OmniIcons.delete,
          label: 'Remove',
          color: OmniPalette.of(context).bad,
          start: false,
        ),
        confirmDismiss: (direction) async {
          if (direction == DismissDirection.startToEnd) {
            unawaited(_setEnabled(a, !on));
            return false;
          }
          return true;
        },
        onDismissed: (_) => _remove(a),
        child: card,
      ),
    );
  }

  Future<void> _setEnabled(AutomationSummary a, bool on) async {
    final api = ref.read(engineApiProvider);
    final automations = ref.read(automationsProvider.notifier);
    final reply = await api.enableAutomation(a.id, on);
    await automations.refresh();
    if (!reply.ok) return;
    // Undo uses what was read here: this screen may be gone by then.
    showMessage(
      'Turned ${a.name} ${on ? 'on' : 'off'}',
      action: 'Undo',
      onAction: () async {
        await api.enableAutomation(a.id, !on);
        await automations.refresh();
      },
    );
  }

  /// Removes [a]. Undo asks the engine to put it back as it was, with its
  /// trust, its on or off and its versions.
  Future<void> _remove(AutomationSummary a) async {
    setState(() => _removing.add(a.id));
    final api = ref.read(engineApiProvider);
    final client = ref.read(engineClientProvider);
    final automations = ref.read(automationsProvider.notifier);
    final saved = await api.automation(a.id);
    final record = saved.value == null
        ? null
        : EngineCalls.automationOf(saved.value!);
    final removed = record == null ? null : await api.removeAutomation(a.id);
    if (record == null || !(removed?.ok ?? false)) {
      await _show(a.id);
      return;
    }
    await automations.refresh();
    showMessage(
      'Removed ${a.name}',
      action: 'Undo',
      onAction: () async {
        // The engine puts it back as it was, on or off, in one step.
        if (!await RuleCalls.restore(client, record)) {
          showMessage('${a.name} could not be put back');
        }
        await automations.refresh();
        await _show(a.id);
      },
    );
  }

  /// Home helpers, Saved values, Ideas for you and Recently removed, each
  /// a row that opens its own page.
  Widget _more(BuildContext context) {
    // Home loads the suggestions when the app opens, so this list only
    // shows what is loaded and starts no read of its own.
    final suggestions = ref.watch(suggestionsProvider.exists)
        ? ref.watch(suggestionsProvider).value ?? const []
        : const [];
    final n = suggestions.length;
    return OmniListGroup(
      children: [
        OmniListRow(
          key: const ValueKey('automations-helpers'),
          icon: OmniIcons.sun,
          title: 'Home helpers',
          subtitle: 'Follow the sun, away lighting',
          chevron: true,
          onTap: () => _push(context, const HomeHelpersPage()),
        ),
        OmniListRow(
          key: const ValueKey('automations-saved-values'),
          icon: OmniIcons.level,
          title: 'Saved values',
          subtitle: 'What automations remember',
          chevron: true,
          onTap: () => _push(context, const VariablesPage()),
        ),
        OmniListRow(
          key: const ValueKey('automations-ideas'),
          icon: OmniIcons.star,
          title: 'Ideas for you',
          subtitle: n == 0
              ? 'Templates to start from'
              : '$n ${n == 1 ? 'automation' : 'automations'} you could add',
          chevron: true,
          onTap: () => _push(context, const IdeasPage()),
        ),
        OmniListRow(
          key: const ValueKey('automations-removed'),
          icon: OmniIcons.delete,
          title: 'Recently removed',
          subtitle: 'Put back one you removed',
          chevron: true,
          divider: false,
          onTap: () => openRecentlyRemoved(context),
        ),
      ],
    );
  }

  /// Shows a swiped row again. A dismissed row must leave the tree for a
  /// frame first, so it comes back as a new row.
  Future<void> _show(String id) async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    _gone.remove(id);
    setState(() => _removing.remove(id));
  }
}

/// What the More menu on the tab's header holds.
enum _AutomationsMore { help }

/// The list with nothing saved yet: both ways to start, a rule or a
/// scene, and typing it. Ideas and Recently removed still follow it.
class _NothingYet extends StatelessWidget {
  const _NothingYet();

  @override
  Widget build(BuildContext context) => OmniEmptyState(
    key: const ValueKey('automations-empty'),
    icon: OmniIcons.automations,
    title: 'No automations yet',
    message:
        'An automation runs on its own, like the desk lamp on at 7 PM. A '
        'scene sets several things at once when you tap it.',
    action: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        OmniButton(
          key: const ValueKey('automations-empty-new'),
          label: 'New automation',
          icon: OmniIcons.add,
          expand: false,
          onPressed: () => openNewAutomation(context),
        ),
        const SizedBox(height: OmniSpace.sm),
        OmniButton(
          key: const ValueKey('automations-empty-new-scene'),
          label: 'New scene',
          icon: OmniIcons.scene,
          kind: OmniButtonKind.ghost,
          expand: false,
          onPressed: () => openSceneEditor(context),
        ),
        const SizedBox(height: OmniSpace.sm),
        OmniButton(
          key: const ValueKey('automations-empty-type-it'),
          label: 'Type what you want',
          kind: OmniButtonKind.ghost,
          expand: false,
          onPressed: () => openTypeIt(context),
        ),
      ],
    ),
  );
}

/// What shows under a row as it is swiped: the action's icon and words.
class _SwipeBackground extends StatelessWidget {
  const _SwipeBackground({
    required this.icon,
    required this.label,
    required this.color,
    required this.start,
  });

  final IconData icon;
  final String label;
  final Color color;
  final bool start;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(vertical: OmniSpace.xs),
    padding: const EdgeInsets.symmetric(horizontal: OmniSpace.lg),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.18),
      borderRadius: BorderRadius.circular(OmniRadii.card),
    ),
    alignment: start ? Alignment.centerLeft : Alignment.centerRight,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color, size: OmniIconSize.control),
        const SizedBox(width: OmniSpace.sm),
        Flexible(
          child: Text(label, style: OmniText.bodyStrong.copyWith(color: color)),
        ),
      ],
    ),
  );
}

/// One automation as a row in its group: its colour only in the icon
/// circle, the name, one line with when it runs (and Off when it is off),
/// and the switch, or Run for a scene, in the trailing slot. When it needs
/// you, the line says why in the warning colour. A tap opens it.
class AutomationCard extends ConsumerStatefulWidget {
  const AutomationCard({
    super.key,
    required this.automation,
    this.onOpen,
    this.onLongPress,
  });

  final AutomationSummary automation;
  final VoidCallback? onOpen;

  /// A hold: the row's quick actions, as a Home tile's.
  final VoidCallback? onLongPress;

  @override
  ConsumerState<AutomationCard> createState() => _AutomationCardState();
}

class _AutomationCardState extends ConsumerState<AutomationCard> {
  bool? _enabled;
  var _retrying = false;

  AutomationSummary get _a => widget.automation;

  @override
  void didUpdateWidget(AutomationCard old) {
    super.didUpdateWidget(old);
    if (old.automation.enabled != _a.enabled) _enabled = null;
  }

  Future<void> _enable(bool on) async {
    setState(() => _enabled = on);
    final reply = await ref.read(engineApiProvider).enableAutomation(_a.id, on);
    if (!mounted) return;
    if (!reply.ok) setState(() => _enabled = null);
    await ref.read(automationsProvider.notifier).refresh();
  }

  Future<void> _retry() async {
    setState(() => _retrying = true);
    final reply = await ref.read(engineApiProvider).runAutomation(_a.id);
    if (!mounted) return;
    setState(() => _retrying = false);
    final run = reply.value?.firstOrNull;
    if (run != null) {
      final failed = run.steps.where((n) => n.error != null).firstOrNull;
      showMessage(
        run.ok
            ? '${_a.name} ran: ${stepsOf(run)} steps'
            : '${_a.name} failed again${failed?.error == null ? '' : ': ${failed!.error}'}',
      );
    }
    await ref.read(automationsProvider.notifier).refresh();
  }

  /// When it runs, in one line: the WHEN and ONLY IF parts of its
  /// sentence, or what a scene sets.
  static String whenLine(AutomationSummary a) {
    if (a.isScene) {
      final sets = a.sentence
          .where((p) => p.kind != SentenceKind.text)
          .map((p) => p.text)
          .join(', ');
      return sets.isEmpty ? 'Scene' : sets;
    }
    final when = [
      for (final p in a.sentence)
        if (p.kind == SentenceKind.when || p.kind == SentenceKind.onlyIf)
          p.text,
    ];
    if (when.isNotEmpty) return when.join(', ');
    return a.isLink ? 'Quick link' : sentenceText(a.sentence);
  }

  @override
  Widget build(BuildContext context) {
    final a = _a;
    final palette = OmniPalette.of(context);
    final on = (_enabled ?? a.enabled) && !a.needsApproval;
    final last = a.lastRun;
    final failedLast = last != null && !last.ok && !a.needsApproval;
    // The summary line: Off when it is off, when it runs, then what else
    // it does and when it runs next.
    final off = !a.isScene && !a.needsApproval && !on;
    final next = a.nextRun;
    // No next run while this phone's automations are stopped.
    final showNext =
        next != null && on && !a.needsApproval && !automationsStopped(ref);
    final summary = SummaryLine([
      (off ? 'Off · ${whenLine(a)}' : whenLine(a), ValueKey('when-${a.id}')),
      if (a.askFirst) ('Asks first', ValueKey('asks-first-${a.id}')),
      if (a.notifyOnRun)
        ('Tells you when it runs', ValueKey('tells-you-${a.id}')),
      if (showNext)
        (
          'Next: ${nextRunWords(next, hour12: ref.watch(hour12Provider))}',
          ValueKey('next-run-${a.id}'),
        ),
    ]);
    return KeyedSubtree(
      key: ValueKey(a.isScene ? 'scene-${a.id}' : 'automation-${a.id}'),
      child: OmniAutomationRow(
        badgeKey: ValueKey('badge-${a.id}'),
        icon: automationIconFor(a),
        color: automationCardColor(a.color),
        name: a.name,
        onTap: widget.onOpen,
        onLongPress: widget.onLongPress,
        summary: summary,
        // Saved with a missing piece: off, and says what it needs. One
        // that is off and waits for your OK too (restored from a backup
        // after a device it uses was removed) says it as well, since the
        // OK alone does not turn it on.
        problem: (!a.needsApproval || !a.enabled) && a.needs.isNotEmpty
            ? 'Off. ${a.needs.first}'
            : null,
        problemKey: ValueKey('needs-${a.id}'),
        extra: [
          // Sets a device the other way from another automation.
          AutomationConflictChip(id: a.id, conflicts: a.conflicts),
          if (failedLast && a.needs.isEmpty) ...[
            Text(
              'Last run failed${last.error == null ? '' : ': ${last.error}'}',
              key: ValueKey('last-failed-${a.id}'),
              style: OmniText.bodyMedium.copyWith(color: palette.bad),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: ValueKey('retry-${a.id}'),
                onPressed: _retrying ? null : _retry,
                icon: const Icon(OmniIcons.retry, size: OmniIconSize.control),
                label: const Text('Retry'),
                style: TextButton.styleFrom(
                  foregroundColor: palette.accent,
                  minimumSize: const Size(OmniTarget.min, OmniTarget.min),
                  padding: const EdgeInsets.symmetric(horizontal: OmniSpace.xs),
                ),
              ),
            ),
          ],
        ],
        trailing: a.isScene && !a.needsApproval
            ? _RunButton(scene: a)
            : a.isScene
            ? null
            : _StateBadge(
                automation: a,
                on: on,
                onChanged: a.needsApproval ? null : _enable,
              ),
      ),
    );
  }
}

/// The trailing switch of a rule's row, in a 48 dp target. A tap turns it
/// on or off. One waiting for review cannot be turned on, so it shows
/// Review in the slot instead.
class _StateBadge extends StatelessWidget {
  const _StateBadge({
    required this.automation,
    required this.on,
    required this.onChanged,
  });

  final AutomationSummary automation;
  final bool on;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final a = automation;
    final palette = OmniPalette.of(context);
    return Semantics(
      container: true,
      button: true,
      toggled: a.needsApproval ? null : on,
      enabled: onChanged != null,
      label: a.needsApproval
          ? '${a.name} waits for your review'
          : a.askFirst
          ? '${a.name}, asks first'
          : a.name,
      hint: a.needsApproval ? null : (on ? 'Turns it off' : 'Turns it on'),
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('enable-${a.id}'),
        borderRadius: BorderRadius.circular(OmniRadii.chip),
        onTap: onChanged == null ? null : () => onChanged!(!on),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: OmniTarget.min,
            minHeight: OmniTarget.min,
          ),
          child: Center(
            child: a.needsApproval
                ? Text(
                    'Review',
                    key: ValueKey('enable-label-${a.id}'),
                    style: OmniText.label.copyWith(color: palette.warn),
                  )
                // The theme's switch, drawn only: the whole slot takes the
                // tap and says what it does.
                : IgnorePointer(
                    child: Switch(
                      key: ValueKey('enable-switch-${a.id}'),
                      value: on,
                      onChanged: (_) {},
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Run on a scene's row: a quiet round button.
class _RunButton extends ConsumerWidget {
  const _RunButton({required this.scene});

  final AutomationSummary scene;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Material(
    color: OmniPalette.of(context).raised,
    shape: const CircleBorder(),
    child: OmniIconAction(
      key: ValueKey('scene-run-${scene.id}'),
      icon: OmniIcons.play,
      label: 'Run ${scene.name}',
      color: OmniPalette.of(context).text,
      onPressed: () => runScene(ref, scene.id, scene.name),
    ),
  );
}

/// Whether this phone runs its own home and its hub is off, so no
/// automation runs on its own (the shell's banner says so, with Start).
bool automationsStopped(WidgetRef ref) =>
    ref.watch(hubLinkProvider) == null &&
    ref.watch(engineStatusProvider).value?['hubRunning'] == false;

/// Whether the list has nothing at all, no rule and no scene, so its own
/// empty state carries the New button and the floating one would be a
/// second. With scenes and no rules the list shows, so the FAB must too.
bool automationsAreEmpty(WidgetRef ref) =>
    switch (ref.watch(automationsProvider)) {
      AsyncData(:final value) => value.isEmpty,
      _ => false,
    };

/// A card's summary parts joined by " · ". A part that does not fit on the
/// line starts the next one, without the dot, so no line starts or ends on
/// one.
class SummaryLine extends StatelessWidget {
  const SummaryLine(this.parts, {super.key});

  final List<(String, Key)> parts;

  static const _dot = ' · ';

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final style = DefaultTextStyle.of(context).style;
      final scaler = MediaQuery.textScalerOf(context);
      final direction = Directionality.of(context);
      double width(String text) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: direction,
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        final w = painter.width;
        painter.dispose();
        return w;
      }

      final dot = width(_dot);
      final lines = <List<Widget>>[];
      var used = 0.0;
      for (final (i, (words, key)) in parts.indexed) {
        final w = width(words);
        if (i > 0 && used + dot + w <= constraints.maxWidth) {
          lines.last.addAll([
            const Text(_dot),
            Text(words, key: key, maxLines: 1, softWrap: false),
          ]);
          used += dot + w;
        } else {
          lines.add([Flexible(child: Text(words, key: key))]);
          used = w;
        }
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in lines)
            Row(mainAxisSize: MainAxisSize.min, children: line),
        ],
      );
    },
  );
}
