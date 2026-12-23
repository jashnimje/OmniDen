import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omniden_engine/omniden_engine.dart' show ruleIdFor;

import '../../api/engine_calls.dart';
import '../../api/rule_calls.dart';
import '../../rules/rule_spec.dart';
import '../../state/clock.dart' show hour12Provider;
import '../../state/providers.dart';
import '../../state/removal.dart';
import '../design/automation_look.dart';
import '../design/design.dart';
import '../home/home_extras.dart' show draftsProvider, homeViewProvider;
import 'automation_insights.dart';
import 'automations_state.dart';
import 'card_look.dart';
import 'diagram/diagram.dart';
import 'dialogs.dart';
import 'review_page.dart';
import 'look_picker.dart';
import 'rule_blocks.dart';
import 'rule_words.dart';
import 'run_options.dart';
import 'share_automation.dart';
import 'test_run.dart';

/// Opens the rule editor: a new rule, one started from [spec] (a filled
/// template), or the stored rule [id].
Future<void> openRuleEditor(
  BuildContext context, {
  String? id,
  Json? spec,
  String? draftId,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => RuleEditorPage(id: id, initial: spec, draftId: draftId),
  ),
);

/// The spec a duplicate starts from: the same rule named "Evening copy",
/// without the original's id, so saving it makes a new rule from its own
/// name instead of colliding with the one it was copied from.
Json duplicateSpec(Json spec) {
  final name = '${spec['name'] ?? ''}'.trim();
  return {
    for (final e in spec.entries)
      if (e.key != 'id') e.key: e.value,
    'name': name.isEmpty ? 'New automation copy' : '$name copy',
  };
}

/// 2.2: WHEN any of these, ONLY IF all of these, THEN in order. The engine
/// compiles and checks the rule; the editor edits its JSON, shows the
/// engine's errors on the rows their rule paths name, dry-runs it and
/// saves it.
class RuleEditorPage extends ConsumerStatefulWidget {
  const RuleEditorPage({
    super.key,
    this.id,
    this.initial,
    this.name,
    this.startOff = false,
    this.untrusted = false,
    this.draftId,
  });

  /// The rule to reopen, or null for a new one.
  final String? id;

  /// The name the list already has for [id], shown while the rule loads.
  final String? name;

  /// Where a new rule starts.
  final Json? initial;

  /// A copy saves switched off, so it never fires beside its original.
  final bool startOff;

  /// A rule from a template someone shared: it saves as theirs, so a step
  /// that runs commands waits for approval.
  final bool untrusted;

  /// The draft this editor opened, removed once it is saved for real, and
  /// saved over when it is kept as a draft again.
  final String? draftId;

  @override
  ConsumerState<RuleEditorPage> createState() => _RuleEditorPageState();
}

enum _Menu { rename, duplicate, share, template, history, remove, deleteDraft }

class _RuleEditorPageState extends ConsumerState<RuleEditorPage> {
  RuleDraft? _draft;
  ApiFailure? _loadFailure;
  String? _notARule;
  var _busy = false;

  /// Whether the reopened rule is approved. An agent's rule waits, and
  /// saving it here keeps it waiting instead of approving it on the way.
  var _approved = true;

  /// A draft whose saved rule was removed since: it edits and saves as a
  /// new rule.
  var _orphaned = false;

  /// The saved rule this page edits, or null for a new one.
  String? get _id => _orphaned ? null : widget.id;

  @override
  void initState() {
    super.initState();
    if (_id == null) {
      _draft = RuleDraft(
        RuleSpec.fromJson(widget.initial ?? const {}),
        words: RuleWords(const []),
      );
      // A prefilled rule (from a device, a tag, an idea) starts clean: back
      // asks to discard it only once the user has changed something.
      unawaited(_loadLabels());
    } else {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    if (_draft case final draft?) {
      dropUndoFor(draft);
      dropDiagramUndoFor(draft);
    }
    _draft?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loadFailure = null);
    // A draft's saved rule may be gone: asked quietly, so the engine's
    // "no automation" does not show as an error first.
    final gone =
        widget.draftId != null &&
        widget.initial != null &&
        ((await ref.read(engineClientProvider).call(EngineCalls.automationGet, {
                  'id': _id,
                }))['error']
                as Map?)?['type'] ==
            'not_found';
    if (!mounted) return;
    if (gone) {
      setState(() {
        _orphaned = true;
        _draft = RuleDraft(
          RuleSpec.fromJson(widget.initial!),
          words: RuleWords(const []),
        );
      });
      showMessage(
        'The automation this draft changed was removed, so it saves as a '
        'new one',
      );
      unawaited(_loadLabels());
      return;
    }
    final reply = await ref.read(engineApiProvider).automation(_id!);
    if (!mounted) return;
    final automation = reply.value;
    if (automation == null) {
      setState(() => _loadFailure = reply.failure);
      return;
    }
    final form = EngineCalls.formOf(automation);
    if (form != null && form != 'rule') {
      setState(() => _notARule = form);
      return;
    }
    // A draft of a saved rule reopens with the draft's edits, not the
    // saved rule, so saving it keeps what was left as a draft.
    final kept = widget.draftId != null ? widget.initial : null;
    setState(() {
      _approved = automation['approved'] != false;
      _draft = RuleDraft(
        RuleSpec.fromJson(
          kept ??
              Map<String, Object?>.from(automation['spec'] as Map? ?? const {}),
        ),
        words: RuleWords(const []),
        id: _id,
      );
    });
    unawaited(_loadLabels());
  }

  /// Asks the engine for the labels of the tokens the rule's fields use,
  /// so its rows read "Web reply · body" instead of the template.
  Future<void> _loadLabels() async {
    final draft = _draft;
    if (draft == null) return;
    final rule = draft.spec.toJson();
    if (!jsonEncode(rule).contains('{{')) return;
    final tokens = await RuleCalls.fetch(
      ref.read(engineClientProvider),
      rule,
      'then[${draft.spec.then.length}]',
    );
    if (!mounted || tokens.isEmpty) return;
    setState(() {
      for (final t in tokens) {
        draft.tokenLabels[t.token] = t.label;
      }
    });
  }

  String get _name => _draft?.spec.name.trim() ?? '';

  Future<void> _rename() async {
    final draft = _draft;
    final name = await askName(
      context,
      title: 'Name this automation',
      // A new name starts from what the rule does, never a template's.
      initial: _name.isEmpty && draft != null
          ? draft.words.suggestedName(
              draft.spec,
              hour12: ref.read(hour12Provider),
            )
          : _name,
    );
    if (name == null || _draft == null) return;
    _draft!.spec.name = name;
    _draft!.changed();
  }

  /// What still keeps Save off, in the WHEN and THEN words of the blocks,
  /// or null when it can save.
  String? _missing(RuleSpec spec) => spec.missing;

  Future<void> _test() async {
    final draft = _draft!;
    setState(() => _busy = true);
    // A rule with no When yet is tried as if it were run by hand.
    final rule = draft.spec.toJson();
    final when = rule['when'];
    if (when is! List || when.isEmpty) {
      rule['when'] = ['manual'];
    }
    // The engine checks a rule's name, and one not named yet is still
    // worth a try before it is saved.
    if ('${rule['name'] ?? ''}'.trim().isEmpty) rule['name'] = 'New automation';
    final reply = await ref.read(engineApiProvider).dryRun(rule: rule, id: _id);
    if (!mounted) return;
    setState(() => _busy = false);
    if (reply.failure case final f?) {
      draft.fail(f);
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => TestRunPage(
          name: _name.isEmpty ? 'New automation' : _name,
          id: _id,
          dryRun: reply.value!.firstOrNull,
          rule: rule,
          unsaved: _draft?.dirty ?? false,
          kind: TestRunKind.test,
        ),
      ),
    );
  }

  Future<void> _save() async {
    final draft = _draft!;
    if (_name.isEmpty) {
      await _rename();
      if (_name.isEmpty || !mounted) return;
    }
    final replace = _id != null ? true : await _replaceOk(_name);
    if (replace == null || !mounted) return;
    setState(() => _busy = true);
    final reply = await ref
        .read(engineApiProvider)
        .saveRule(
          draft.spec.toJson(),
          id: _id,
          trusted: !widget.untrusted && (_id == null || _approved),
          replace: replace,
        );
    if (!mounted) return;
    setState(() => _busy = false);
    if (reply.failure case final f?) {
      draft.fail(f);
      return;
    }
    draft.dirty = false;
    final container = containerOf(ref);
    if (widget.draftId case final id?) {
      await container.read(homeViewProvider).removeDraft(id);
      container.invalidate(draftsProvider);
    }
    await container.read(automationsProvider.notifier).refresh();
    if (!mounted) return;
    final saved = reply.value!;
    // Saved, but kept off until what it needs is set up (gap 24).
    if (saved['needs'] case [final Map need, ...]) {
      showMessage('Saved $_name. It stays off: ${need['words']}');
      Navigator.of(context).pop();
      return;
    }
    final navigator = Navigator.of(context);
    if (saved['approved'] == false) {
      showMessage('Saved $_name. It runs once you approve it');
      await navigator.pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => ReviewPage(id: '${saved['id'] ?? _id}'),
        ),
      );
      return;
    }
    if (widget.startOff && _id == null && saved['id'] is String) {
      await container
          .read(engineApiProvider)
          .enableAutomation(saved['id'] as String, false);
      await container.read(automationsProvider.notifier).refresh();
      showMessage('Saved $_name. It stays off until you turn it on');
    } else {
      showMessage('Saved $_name');
    }
    navigator.pop();
  }

  /// Keeps what is here as a draft that never runs (Decision 12).
  Future<bool> _saveDraft() async {
    final container = containerOf(ref);
    final reply = await container
        .read(homeViewProvider)
        .saveDraft(
          {..._draft!.spec.toJson(), 'name': ?(_name.isEmpty ? null : _name)},
          id: widget.draftId ?? _draftOfThisRule(),
          editing: _id,
        );
    if (reply['ok'] != true) {
      showMessage(errorMessage(reply));
      return false;
    }
    container.invalidate(draftsProvider);
    showMessage('Kept as a draft. It does not run');
    return true;
  }

  /// The draft already kept of the saved rule this page edits, so a second
  /// Save as draft replaces it rather than keeping two.
  String? _draftOfThisRule() {
    final id = _id;
    if (id == null) return null;
    final drafts = ref.read(draftsProvider).value ?? const <Json>[];
    final kept = drafts.where((d) => d['editing'] == id).firstOrNull;
    return kept == null ? null : '${kept['id']}';
  }

  /// Deletes the draft this page opened, with Undo, and leaves.
  Future<void> _deleteDraft() async {
    final id = widget.draftId!;
    final calls = ref.read(homeViewProvider);
    final spec = widget.initial ?? _draft!.spec.toJson();
    final editing = widget.id;
    final reply = await calls.removeDraft(id);
    if (!mounted) return;
    if (reply['ok'] != true) {
      showMessage(errorMessage(reply));
      return;
    }
    ref.invalidate(draftsProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    _draft!.dirty = false;
    Navigator.of(context).pop();
    showMessage(
      'Deleted the draft',
      action: 'Undo',
      onAction: () async {
        await calls.saveDraft(spec, id: id, editing: editing);
        container.invalidate(draftsProvider);
      },
    );
  }

  /// A new rule takes the id its name gives, so a name another automation
  /// has is asked about first: true to replace that rule, false when the
  /// id is free, and null to go back and rename.
  Future<bool?> _replaceOk(String name) async {
    final id = ruleIdFor(name);
    final existing = (ref.read(automationsProvider).value ?? const [])
        .where((a) => a.id == id)
        .firstOrNull;
    if (existing == null) return false;
    if (existing.source != 'rule') {
      _draft!.fail(
        ApiFailure('exists', 'name taken', [
          (
            path: 'name',
            message:
                'there is a ${existing.source ?? 'automation'} called '
                '${existing.name}. Give this automation another name',
          ),
        ]),
      );
      return null;
    }
    final replace = await confirm(
      context,
      title: 'Replace ${existing.name}?',
      body:
          'There is an automation called ${existing.name} already. Saving this one '
          'replaces it. Rename this one to keep both.',
      action: 'Replace',
      destructive: true,
    );
    return replace ? true : null;
  }

  /// Removes it at once. The engine keeps it in Recently removed, so Undo
  /// puts it back as it was, on or off, with its versions.
  Future<void> _remove() async {
    final automations = ref.read(automationsProvider.notifier);
    final id = _id!;
    final removed = await removeWithUndo(
      ref,
      command: EngineCalls.automationRemove,
      args: {'id': id},
      what: _name,
      after: automations.refresh,
      orUndo: (command: RuleCalls.unremove, args: {'id': id}),
    );
    if (!removed || !mounted) return;
    _draft!.dirty = false;
    Navigator.of(context).pop();
  }

  /// The kinds "Add a step" offers. A WHEN or THEN still empty shows its
  /// own target in its block, which is the one way to fill it, so it is
  /// left out here until that block has something.
  static List<SentenceKind> _addable(RuleSpec spec) => [
    if (spec.when.isNotEmpty) SentenceKind.when,
    SentenceKind.onlyIf,
    if (spec.then.isNotEmpty) SentenceKind.then,
  ];

  /// What the end block says for [kinds]: "Add a step" once it can add
  /// one, else the checks it offers.
  static String _addLabel(List<SentenceKind> kinds) =>
      kinds.contains(SentenceKind.then)
      ? 'Add a step'
      : kinds.contains(SentenceKind.when)
      ? 'Add another WHEN or an ONLY IF'
      : 'Add an ONLY IF';

  /// The one "Add a step": asks which kind, then opens that kind's picker.
  /// With one kind to offer it goes straight to that picker.
  Future<void> _addAStep(RuleDraft draft) async {
    final kinds = _addable(draft.spec);
    final kind = kinds.length == 1
        ? kinds.single
        : await showPickerSheet<SentenceKind>(
            context,
            title: _addLabel(kinds),
            sections: [
              PickerSection([
                if (kinds.contains(SentenceKind.when))
                  PickerItem(
                    key: const ValueKey('add-part-when'),
                    value: SentenceKind.when,
                    title: 'When',
                    subtitle: 'Something that starts it',
                    icon: SentenceColors.iconOf(SentenceKind.when),
                  ),
                PickerItem(
                  key: const ValueKey('add-part-onlyIf'),
                  value: SentenceKind.onlyIf,
                  title: 'Only if',
                  subtitle: 'A check that has to be true',
                  icon: SentenceColors.iconOf(SentenceKind.onlyIf),
                ),
                if (kinds.contains(SentenceKind.then))
                  PickerItem(
                    key: const ValueKey('add-part-then'),
                    value: SentenceKind.then,
                    title: 'Then',
                    subtitle: 'Something it does',
                    icon: SentenceColors.iconOf(SentenceKind.then),
                  ),
              ]),
            ],
          );
    if (kind == null || !mounted) return;
    final spec = draft.spec;
    switch (kind) {
      case SentenceKind.when:
        await addTrigger(context, draft);
      case SentenceKind.onlyIf:
        await addCondition(context, draft, spec.onlyIf, path: 'onlyIf');
      default:
        await StepBlock(
          draft: draft,
          steps: spec.then,
          path: 'then',
          allowKeep: true,
        ).add(context);
    }
  }

  Future<void> _onMenu(_Menu choice) async {
    final draft = _draft!;
    switch (choice) {
      case _Menu.rename:
        await _rename();
      case _Menu.duplicate:
        // A copy of what is on screen, as a new rule that is not saved yet.
        // It takes this page's place unless this page has unsaved edits,
        // so saving the copy goes back to the list.
        final copy = MaterialPageRoute<void>(
          builder: (_) => RuleEditorPage(
            initial: duplicateSpec(draft.spec.toJson()),
            startOff: true,
          ),
        );
        final navigator = Navigator.of(context);
        await (draft.dirty
            ? navigator.push<void>(copy)
            : navigator.pushReplacement<void, void>(copy));
      case _Menu.share:
        await shareAutomation(context, ref, _id!, _name);
      case _Menu.template:
        await saveAsTemplate(context, ref, _id!, _name);
      case _Menu.history:
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) =>
                TestRunPage(name: _name, id: _id, kind: TestRunKind.runs),
          ),
        );
      case _Menu.remove:
        await _remove();
      case _Menu.deleteDraft:
        await _deleteDraft();
    }
  }

  @override
  Widget build(BuildContext context) {
    final things = ref.watch(ruleThingsProvider);
    final automations = ref.watch(automationsProvider).value ?? const [];
    final view = ref.watch(ruleViewProvider);
    final draft = _draft;
    if (draft != null) {
      draft
        ..words = RuleWords(
          things,
          {for (final a in automations) a.id: a.name},
          draft.tokenLabels,
          draft.served,
        )
        ..automations = [
          for (final a in automations)
            if (a.id != _id) a,
        ]
        ..wordsFrom = ref.read(engineClientProvider);
      unawaited(draft.fetchWords());
    }
    if (draft == null) {
      return EditorPage(
        // The list's name for it, never its id, until the rule is read.
        title: widget.name ?? 'Automation',
        onPrimary: null,
        state: switch ((_loadFailure, _notARule)) {
          (final ApiFailure f, _) => OmniLoad.error(f.message, _load),
          (_, String _) => const OmniLoad.empty(),
          _ => const OmniLoad.loading(),
        },
        empty: OmniEmptyState(
          key: const ValueKey('rule-not-a-rule'),
          icon: OmniIcons.info,
          title: 'This is a ${_notARule ?? 'link'}, not a rule',
          message: 'Open it from the Automations list to see its runs.',
        ),
        children: (_) => const [],
      );
    }
    return ListenableBuilder(
      listenable: draft,
      builder: (context, _) {
        final spec = draft.spec;
        final missing = _missing(spec);
        final loose = draft.looseIssues;
        final ready = !_busy && missing == null;
        // Test run as soon as Then has a step, before the rule has a When.
        final testable = !_busy && spec.then.isNotEmpty;
        return EditorPage(
          title: _name.isEmpty ? 'New automation' : _name,
          dirty: draft.dirty,
          discardWhat: _id == null
              ? 'this new automation'
              : _name.isEmpty
              ? 'this automation'
              : _name,
          discardNew: _id == null,
          onDiscard: () => draft.dirty = false,
          onSaveDraft: _saveDraft,
          actions: [
            PopupMenuButton<_Menu>(
              key: const ValueKey('rule-menu'),
              tooltip: 'More',
              icon: Icon(OmniIcons.more, color: OmniPalette.of(context).muted),
              onSelected: _onMenu,
              itemBuilder: (_) => [
                const PopupMenuItem(value: _Menu.rename, child: Text('Rename')),
                if (widget.draftId != null)
                  const PopupMenuItem(
                    key: ValueKey('rule-delete-draft'),
                    value: _Menu.deleteDraft,
                    child: Text('Delete this draft'),
                  ),
                if (_id != null) ...[
                  const PopupMenuItem(
                    key: ValueKey('rule-duplicate'),
                    value: _Menu.duplicate,
                    child: Text('Duplicate'),
                  ),
                  const PopupMenuItem(
                    key: ValueKey('rule-share'),
                    value: _Menu.share,
                    child: Text('Share'),
                  ),
                  const PopupMenuItem(
                    key: ValueKey('rule-save-template'),
                    value: _Menu.template,
                    child: Text('Save as a template'),
                  ),
                  const PopupMenuItem(
                    value: _Menu.history,
                    child: Text('Runs'),
                  ),
                  PopupMenuItem(
                    value: _Menu.remove,
                    child: Text(
                      'Remove',
                      style: OmniText.body.copyWith(
                        color: OmniPalette.of(context).bad,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
          // Both views edit [draft], so a change in one shows in the other.
          // The blocks reach the diagram from Options, so the switch shows
          // only on the diagram, to come back.
          views: view != RuleView.diagram
              ? null
              : OmniSegmented<RuleView>(
                  key: const ValueKey('rule-view'),
                  segments: const [
                    OmniSegment(RuleView.sentence, 'Sentence'),
                    OmniSegment(RuleView.diagram, 'Diagram'),
                  ],
                  selected: view,
                  onChanged: (v) => ref.read(ruleViewProvider.notifier).set(v),
                ),
          banners: [
            if (widget.untrusted)
              const OmniBanner.info(
                'From a shared template. Steps that run commands wait for '
                'your approval after you save.',
                key: ValueKey('rule-from-shared'),
              ),
            if (!_approved)
              OmniBanner.warning(
                'Made by an agent. It runs only after you approve this '
                'exact version.',
                key: const ValueKey('rule-needs-approval'),
                actionLabel: 'Review',
                onAction: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(builder: (_) => ReviewPage(id: _id!)),
                ),
              ),
            if (draft.failure != null)
              OmniBanner.error(
                [
                  if (loose.isNotEmpty) ...loose,
                  if (loose.length < draft.failure!.issues.length)
                    'Fix the rows marked in red.',
                  if (draft.failure!.issues.isEmpty) draft.failure!.message,
                ].join('\n'),
                key: const ValueKey('rule-errors'),
              ),
          ],
          secondaryLabel: 'Test run',
          secondaryKey: const ValueKey('rule-test'),
          onSecondary: testable ? _test : null,
          primaryKey: const ValueKey('rule-save'),
          onPrimary: ready ? _save : null,
          missing: missing,
          canvas: view == RuleView.diagram
              ? (context) => KeyedSubtree(
                  key: const ValueKey('rule-diagram'),
                  child: DiagramEditor(draft: draft, id: _id),
                )
              : null,
          children: view == RuleView.diagram
              ? null
              : (context) => [
                  KeyedSubtree(
                    key: const ValueKey('rule-editor'),
                    child: _Header(draft: draft, onRename: _rename),
                  ),
                  // The blocks are one chain, a joint the whole gap
                  // between two, so they read as one sentence.
                  OmniBlock.item(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TriggerBlock(
                          draft: draft,
                          addable: false,
                          margin: EdgeInsets.zero,
                        ),
                        // An empty Only if is not shown. Add a step offers
                        // it.
                        if (spec.onlyIf.isNotEmpty ||
                            draft.errorAt('onlyIf') != null) ...[
                          const OmniRuleJoint(kind: SentenceKind.onlyIf),
                          ConditionBlock(
                            draft: draft,
                            conditions: spec.onlyIf,
                            path: 'onlyIf',
                            addable: false,
                            margin: EdgeInsets.zero,
                          ),
                        ],
                        const OmniRuleJoint(kind: SentenceKind.then),
                        StepBlock(
                          draft: draft,
                          steps: spec.then,
                          path: 'then',
                          allowKeep: true,
                          addable: false,
                          margin: EdgeInsets.zero,
                        ),
                      ],
                    ),
                  ),
                  if (spec.stopOnError)
                    Text(
                      'Stops at the first step that fails.',
                      style: OmniText.captionOf(context),
                    ),
                  OmniBlock.item(
                    child: _AddAStep(
                      label: _addLabel(_addable(spec)),
                      onTap: () => _addAStep(draft),
                    ),
                  ),
                  _Options(
                    draft: draft,
                    onDiagram: () => ref
                        .read(ruleViewProvider.notifier)
                        .set(RuleView.diagram),
                  ),
                  // A saved rule: its last run, clashes, why it did not
                  // run, and its versions.
                  if (_id != null)
                    OmniDisclosure(
                      key: const ValueKey('rule-activity'),
                      icon: OmniIcons.time,
                      title: 'Activity',
                      summary: 'Last runs and why one was skipped',
                      storageId: 'rule-activity',
                      children: [
                        LastRunSection(id: _id!),
                        AutomationInsights(id: _id!, onRestored: _load),
                      ],
                    ),
                ],
        );
      },
    );
  }
}

/// The top of the editor: the automation's icon on its colour and how
/// to change it. A tap renames it.
class _Header extends StatelessWidget {
  const _Header({required this.draft, required this.onRename});

  final RuleDraft draft;
  final VoidCallback onRename;

  @override
  Widget build(BuildContext context) {
    final spec = draft.spec;
    final name = spec.name.trim();
    final color = automationCardColor(spec.color);
    // "Tap a word" means nothing until a block has words in it.
    final hasWords =
        spec.when.isNotEmpty || spec.onlyIf.isNotEmpty || spec.then.isNotEmpty;
    final nameHint = name.isEmpty
        ? 'Tap here to give it a name'
        : 'Tap here to rename it';
    return Semantics(
      button: true,
      label: name.isEmpty ? 'Name this automation' : 'Rename $name',
      excludeSemantics: true,
      child: InkWell(
        key: const ValueKey('rule-name'),
        borderRadius: BorderRadius.circular(OmniRadii.card),
        onTap: onRename,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: OmniSpace.targetLarge),
          child: Row(
            children: [
              Container(
                width: OmniSpace.targetLarge,
                height: OmniSpace.targetLarge,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(OmniShape.lg),
                ),
                child: Icon(
                  automationIcon(spec.icon),
                  color: OmniCardColors.onCard,
                  fill: 1,
                  size: 30,
                ),
              ),
              const SizedBox(width: OmniSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // The name is the page's title, so it is not said
                    // twice here.
                    if (hasWords) ...[
                      const Text(
                        'Tap a word to change it',
                        key: ValueKey('rule-words-hint'),
                        style: OmniText.bodyStrong,
                      ),
                      Text(nameHint, style: OmniText.captionOf(context)),
                    ] else
                      Text(nameHint, style: OmniText.bodyStrong),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The dashed "+ Add a step" block at the end of the steps, worded for
/// what it can add while a block is still empty.
class _AddAStep extends StatelessWidget {
  const _AddAStep({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(OmniRadii.step),
          side: BorderSide(color: palette.outline, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('rule-add-a-step'),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: OmniSpace.targetLarge),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(OmniIcons.add, color: palette.accent),
                const SizedBox(width: OmniSpace.sm),
                Flexible(
                  child: Text(
                    label,
                    key: const ValueKey('rule-add-a-step-label'),
                    style: OmniText.button.copyWith(color: palette.accent),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Options, collapsed: how the automation runs (ask first, notify, stop
/// at the first failure), how it looks, and the diagram. Each is a field
/// of the rule spec the engine acts on.
class _Options extends StatelessWidget {
  const _Options({required this.draft, required this.onDiagram});

  final RuleDraft draft;
  final VoidCallback onDiagram;

  /// The engine's mode for a rule that names none.
  static String _defaultMode(RuleSpec spec) =>
      spec.then.any((s) => s is KeepStep) ? RunModes.parallel : RunModes.single;

  /// What is set, so most people never need to open it.
  static String _summary(RuleSpec spec) {
    final set = [
      if (spec.askFirst) 'Asks first',
      if (spec.notifyOnRun) 'Notifies',
      if (spec.stopOnError) 'Stops on a failure',
      if (spec.mode case final mode?) runModeWords(mode),
      if (spec.cooldownSeconds > 0)
        '${durationText(spec.cooldownSeconds * 1000)} between runs',
    ];
    return set.isEmpty ? 'Ask first, notify, colour and icon' : set.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final spec = draft.spec;
    final color = automationCardColor(spec.color);
    final keeps = spec.then.any((s) => s is KeepStep);
    final askError = draft.errorAt('askFirst');
    return OmniDisclosure(
      key: const ValueKey('rule-options'),
      icon: OmniIcons.edit,
      title: 'Options',
      summary: askError ?? _summary(spec),
      storageId: 'rule-options',
      // An error on Ask first opens it, so the reason is in view.
      initiallyOpen: askError != null,
      children: [
        OmniListRow(
          key: const ValueKey('rule-ask-first'),
          icon: AutomationLook.askIcon,
          title: 'Ask before running',
          subtitle:
              askError ??
              (keeps && !spec.askFirst
                  ? 'Not with a keep step: a keep holds its value on its own, '
                        'so there is no run to ask about.'
                  : 'When its WHEN happens, a notification asks first. '
                        'Running it yourself never asks.'),
          subtitleLines: 3,
          onTap: keeps && !spec.askFirst
              ? null
              : () {
                  spec.askFirst = !spec.askFirst;
                  draft.changed();
                },
          trailing: Switch(
            value: spec.askFirst,
            // One set before a keep was added can still be turned off.
            onChanged: keeps && !spec.askFirst
                ? null
                : (v) {
                    spec.askFirst = v;
                    draft.changed();
                  },
          ),
        ),
        OmniListRow(
          key: const ValueKey('rule-notify-on-run'),
          icon: OmniIcons.notifications,
          title: 'Notify when it runs',
          subtitle: 'A notification each time it finishes.',
          onTap: () {
            spec.notifyOnRun = !spec.notifyOnRun;
            draft.changed();
          },
          trailing: Switch(
            value: spec.notifyOnRun,
            onChanged: (v) {
              spec.notifyOnRun = v;
              draft.changed();
            },
          ),
        ),
        OmniListRow(
          key: const ValueKey('rule-run-mode'),
          icon: OmniIcons.repeat,
          title: 'If it starts again while running',
          subtitle:
              draft.errorAt('mode') ??
              runModeWords(spec.mode ?? _defaultMode(spec)),
          subtitleLines: 2,
          chevron: true,
          onTap: () async {
            final mode = await pickRunMode(
              context,
              spec.mode ?? _defaultMode(spec),
              keeps: keeps,
            );
            if (mode == null) return;
            spec.mode = mode == _defaultMode(spec) && spec.mode == null
                ? null
                : mode;
            draft.changed();
          },
        ),
        OmniListRow(
          key: const ValueKey('rule-cooldown'),
          icon: OmniIcons.wait,
          title: 'Wait between runs',
          subtitle:
              draft.errorAt('cooldownSeconds') ??
              (spec.cooldownSeconds > 0
                  ? 'At least ${durationText(spec.cooldownSeconds * 1000)} '
                        'between two runs'
                  : 'None: it runs every time'),
          subtitleLines: 2,
          chevron: true,
          onTap: () async {
            final seconds = await pickCooldown(context, spec.cooldownSeconds);
            if (seconds == null) return;
            spec.cooldownSeconds = seconds;
            draft.changed();
          },
        ),
        OmniListRow(
          key: const ValueKey('rule-look'),
          leading: Container(
            width: OmniIconSize.box,
            height: OmniIconSize.box,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(OmniRadii.iconBox),
            ),
            child: Icon(
              automationIcon(spec.icon),
              color: OmniCardColors.onCard,
              size: OmniIconSize.boxGlyph,
            ),
          ),
          title: 'Colour and icon',
          subtitle: lookWords((color: spec.color, icon: spec.icon)),
          chevron: true,
          onTap: () async {
            final look = await pickLook(context, (
              color: spec.color,
              icon: spec.icon,
            ));
            if (look == null) return;
            spec
              ..color = look.color
              ..icon = look.icon;
            draft.changed();
          },
        ),
        OmniListRow(
          key: const ValueKey('rule-stop-on-error'),
          icon: OmniIcons.error,
          title: 'Stop at the first failed step',
          subtitle: 'Otherwise every step runs, and failures are noted.',
          subtitleLines: 2,
          onTap: () {
            spec.stopOnError = !spec.stopOnError;
            draft.changed();
          },
          trailing: Switch(
            value: spec.stopOnError,
            onChanged: (v) {
              spec.stopOnError = v;
              draft.changed();
            },
          ),
        ),
        OmniListRow(
          key: const ValueKey('rule-diagram-view'),
          icon: OmniIcons.branch,
          title: 'See it as a diagram',
          subtitle: 'Every step as a box, joined in order.',
          chevron: true,
          divider: false,
          onTap: onDiagram,
        ),
      ],
    );
  }
}
