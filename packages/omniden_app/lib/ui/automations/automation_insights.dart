import 'dart:async';

import 'package:flutter/material.dart';

import '../../state/clock.dart' show hour12Provider;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../api/engine_calls.dart';
import '../../api/rules_core_calls.dart';
import '../../state/providers.dart';
import '../../state/removal.dart' show showUndo;
import '../design/design.dart';
import 'automations_state.dart';
import 'dialogs.dart';
import 'rule_blocks.dart' show RuleDraft;
import 'test_run.dart' show TestRunKind, TestRunPage;

/// Why [id] clashes with other automations, from the automation list the
/// engine sends with each row's clashes.
List<String> conflictsOf(WidgetRef ref, String id) =>
    (ref.watch(automationsProvider).value ?? const <AutomationSummary>[])
        .where((a) => a.id == id)
        .firstOrNull
        ?.conflicts ??
    const [];

/// A warning chip on an automation's card when it sets a device the other
/// way from another automation on the same trigger. Nothing otherwise.
class AutomationConflictChip extends StatelessWidget {
  const AutomationConflictChip({
    super.key,
    required this.id,
    required this.conflicts,
  });

  final String id;

  /// The reason of each clash.
  final List<String> conflicts;

  @override
  Widget build(BuildContext context) {
    if (conflicts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: OmniGap.inline),
      child: Semantics(
        label: 'Clashes with another automation: ${conflicts.first}',
        excludeSemantics: true,
        child: Container(
          key: ValueKey('conflict-$id'),
          padding: const EdgeInsets.symmetric(
            horizontal: OmniSpace.sm,
            vertical: OmniSpace.xs,
          ),
          decoration: BoxDecoration(
            color: OmniPalette.of(context).warnSoft,
            borderRadius: BorderRadius.circular(OmniRadii.chip),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                OmniIcons.warning,
                size: OmniIconSize.inline,
                color: OmniPalette.of(context).warn,
              ),
              const SizedBox(width: OmniGap.text),
              Flexible(
                child: Text(
                  conflicts.length == 1
                      ? 'Clashes with another automation'
                      : 'Clashes with ${conflicts.length} automations',
                  style: OmniText.caption.copyWith(
                    color: OmniPalette.of(context).warn,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The bottom of an automation's page: why it clashes with another one,
/// the triggers that fired without a run and why, and its earlier versions
/// with Restore. [onRestored] reloads the page with the version restored.
class AutomationInsights extends ConsumerStatefulWidget {
  const AutomationInsights({super.key, required this.id, this.onRestored});

  final String id;
  final VoidCallback? onRestored;

  @override
  ConsumerState<AutomationInsights> createState() => _AutomationInsightsState();
}

class _AutomationInsightsState extends ConsumerState<AutomationInsights> {
  List<SkipRecord>? _skips;
  List<VersionRecord>? _versions;
  var _restoring = false;

  /// Whether it has a real run in the log, so "nothing was stopped" is
  /// not said of a rule that was never set off.
  var _everRan = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final client = ref.read(engineClientProvider);
    final api = ref.read(engineApiProvider);
    final args = RulesCoreCalls.idArgs(widget.id);
    final skips = await client.call(RulesCoreCalls.skips, args);
    final versions = await client.call(RulesCoreCalls.versions, args);
    final runs = await api.runLog(id: widget.id, limit: 20);
    if (!mounted) return;
    setState(() {
      // A failed read keeps the plain "nothing was stopped" words.
      _everRan =
          runs.failure != null || runs.or(const []).any((r) => !r.dryRun);
      _skips = skips['ok'] == true ? RulesCoreCalls.skipsOf(skips) : const [];
      _versions = versions['ok'] == true
          ? RulesCoreCalls.versionsOf(versions)
          : const [];
    });
  }

  /// Goes back to [v] at once. What it did until now is kept as the newest
  /// version, so Undo goes back to that.
  Future<void> _restore(VersionRecord v) async {
    setState(() => _restoring = true);
    final client = ref.read(engineClientProvider);
    final automations = ref.read(automationsProvider.notifier);
    final result = await callEngine(
      ref,
      RulesCoreCalls.restore,
      RulesCoreCalls.restoreArgs(widget.id, v.version),
    );
    if (!mounted) return;
    setState(() => _restoring = false);
    if (result['ok'] != true) return;
    final text = result['approved'] == false
        ? 'Restored. It runs once you approve it'
        : 'Restored the version from ${whenInline(v.at)}';
    final versions = await client.call(
      RulesCoreCalls.versions,
      RulesCoreCalls.idArgs(widget.id),
    );
    final before = versions['ok'] == true
        ? RulesCoreCalls.versionsOf(versions).firstOrNull
        : null;
    if (before == null) {
      showMessage(text);
    } else {
      showUndo(
        text,
        (
          command: RulesCoreCalls.restore,
          args: RulesCoreCalls.restoreArgs(widget.id, before.version),
        ),
        client: client,
        what: 'The version before',
        after: () async {
          await automations.refresh();
          if (mounted) {
            await _load();
            widget.onRestored?.call();
          }
        },
      );
    }
    await automations.refresh();
    if (!mounted) return;
    await _load();
    widget.onRestored?.call();
  }

  @override
  Widget build(BuildContext context) {
    final conflicts = conflictsOf(ref, widget.id);
    final skips = _skips;
    final versions = _versions;
    return Column(
      key: const ValueKey('automation-insights'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, reason) in conflicts.indexed)
          Padding(
            padding: const EdgeInsets.only(top: OmniSpace.sm),
            child: OmniBanner.warning(
              'This clashes with another automation. $reason.',
              key: ValueKey('conflict-reason-$i'),
            ),
          ),
        const OmniSectionHeader('Why didn\'t it run?'),
        if (skips == null)
          const OmniListSkeleton(rows: 1, label: 'Reading why it did not run')
        else if (skips.isEmpty && !_everRan)
          const OmniEmptyState(
            key: ValueKey('skips-never-ran'),
            icon: OmniIcons.time,
            title: 'It has not been set off yet',
            message:
                'When its WHEN happens and a check or a setting stops '
                'it, the reason shows here.',
            compact: true,
          )
        else if (skips.isEmpty)
          const OmniEmptyState(
            key: ValueKey('skips-none'),
            icon: OmniIcons.check,
            title: 'Nothing was stopped',
            message: 'Each time it was set off, it ran.',
            compact: true,
          )
        else
          for (final (i, s) in skips.indexed)
            OmniListRow(
              key: ValueKey('skip-$i'),
              icon: Symbols.block_rounded,
              title: s.text,
              subtitle: whenText(s.at, hour12: ref.watch(hour12Provider)),
            ),
        const OmniSectionHeader('History'),
        if (versions == null)
          const OmniListSkeleton(rows: 1, label: 'Reading its history')
        else if (versions.isEmpty)
          const OmniEmptyState(
            key: ValueKey('versions-none'),
            icon: OmniIcons.time,
            title: 'No earlier versions yet',
            message: 'Each save keeps the one before, up to 10.',
            compact: true,
          )
        else
          for (final v in versions)
            _VersionRow(
              version: v,
              onRestore: _restoring ? null : () => _restore(v),
            ),
      ],
    );
  }
}

/// "Pretend this just happened": a dry run of the rule on screen from its trigger [index],
/// with an event the engine makes up for that trigger, shown step by step.
/// Nothing is sent to any device.
class TryAsIfButton extends ConsumerStatefulWidget {
  const TryAsIfButton({super.key, required this.draft, required this.index});

  final RuleDraft draft;
  final int index;

  @override
  ConsumerState<TryAsIfButton> createState() => _TryAsIfButtonState();
}

class _TryAsIfButtonState extends ConsumerState<TryAsIfButton> {
  var _busy = false;

  Future<void> _try() async {
    final draft = widget.draft;
    // A saved rule carries its id, so the page can run it for real.
    final id = draft.id;
    setState(() => _busy = true);
    final rule = draft.spec.toJson();
    // The engine checks a rule's name, and one not named yet is still worth
    // a try, as the editor's Test run gives it.
    if ('${rule['name'] ?? ''}'.trim().isEmpty) rule['name'] = 'New automation';
    final result = await ref
        .read(engineClientProvider)
        .call(
          EngineCalls.automationDryRun,
          RulesCoreCalls.tryAsIfArgs(rule, widget.index, id: id),
        );
    if (!mounted) return;
    setState(() => _busy = false);
    if (result['ok'] != true) {
      draft.fail(ApiFailure.of(result));
      return;
    }
    final run = [
      for (final j in EngineCalls.dryRuns(result)) RunRecord.fromJson(j),
    ].firstOrNull;
    final name = draft.spec.name.trim();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => TestRunPage(
          name: name.isEmpty ? 'New automation' : name,
          id: id,
          dryRun: run,
          rule: draft.spec.toJson(),
          unsaved: id == null || draft.dirty,
          kind: TestRunKind.tryAsIf,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Align(
    // The block's own action row, at the start like its Add link, so it
    // reads as part of the trigger above it.
    alignment: AlignmentDirectional.centerStart,
    child: TextButton.icon(
      key: ValueKey('try-as-if-${widget.index}'),
      // Like Test run, it waits for a THEN: a rule that does nothing has
      // nothing to show.
      onPressed: _busy || widget.draft.spec.then.isEmpty ? null : _try,
      icon: const Icon(OmniIcons.test, size: OmniIconSize.control),
      label: const Text('Pretend this just happened'),
      style: TextButton.styleFrom(
        minimumSize: const Size(OmniTarget.min, OmniTarget.min),
      ),
    ),
  );
}

class _VersionRow extends StatelessWidget {
  const _VersionRow({required this.version, required this.onRestore});

  final VersionRecord version;
  final VoidCallback? onRestore;

  @override
  Widget build(BuildContext context) => Padding(
    key: ValueKey('version-${version.version}'),
    padding: const EdgeInsets.only(bottom: OmniSpace.sm),
    child: OmniCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Saved until ${whenInline(version.at)}'
                  '${version.byYou ? '' : ', made by an agent'}',
                  style: OmniText.bodyStrong,
                ),
              ),
              TextButton(
                key: ValueKey('restore-${version.version}'),
                onPressed: onRestore,
                style: TextButton.styleFrom(
                  minimumSize: const Size(OmniSpace.target, OmniSpace.target),
                ),
                child: Semantics(
                  label:
                      'Restore the version saved until '
                      '${whenInline(version.at)}',
                  excludeSemantics: true,
                  child: const Text('Restore'),
                ),
              ),
            ],
          ),
          if (version.sentence.isNotEmpty)
            AutomationSentence(version.sentence)
          else
            Text(version.name, style: OmniText.captionOf(context)),
        ],
      ),
    ),
  );
}
