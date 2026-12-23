/// A project's tests: one per requirement with a check, each with its last
/// result in the simulator and on the real board. Run tests runs every
/// check in the simulator on the latest code version. A check on the board
/// reads the board's port, or takes the meter reading or what the maker
/// saw.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:omniden_catalog/omniden_catalog.dart' show MakerCap;

import '../../api/project_calls.dart';
import '../../api/screen_calls.dart';
import '../../state/maker_support.dart';
import '../../state/providers.dart';
import '../design/design.dart';
import 'plan_page.dart' show requirementDot;
import 'project_actions.dart';
import 'project_data.dart';
import 'requirement_sheet.dart';

class TestsPage extends ConsumerStatefulWidget {
  const TestsPage({super.key, required this.id});

  final String id;

  @override
  ConsumerState<TestsPage> createState() => _TestsPageState();
}

class _TestsPageState extends ConsumerState<TestsPage> {
  var _running = false;
  String? _summary;

  Future<void> _run() async {
    setState(() {
      _running = true;
      _summary = null;
    });
    final r = await projectCall(ref, widget.id, ProjectCalls.test);
    if (!mounted) return;
    setState(() {
      _running = false;
      if (r['ok'] == true) {
        _summary =
            '${r['passed']} of ${r['of']} pass in the simulator'
            '${r['version'] == null ? '' : ' on code version ${r['version']}'}';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(projectProvider(widget.id));
    final p = value.value;
    final checked = p?.requirements.where((r) => r.check != null).toList();
    return ListPage(
      title: 'Tests',
      state: OmniLoad.of(
        value,
        onRetry: () => ref.invalidate(projectProvider(widget.id)),
        error: 'The tests did not load.',
      ),
      banners: [
        if (_summary case final s?)
          OmniBanner.info(s, key: const ValueKey('tests-summary')),
        if (p != null && !p.trusted)
          const OmniBanner.warning(
            'Trust this project on its page before its checks run.',
          ),
      ],
      bottom: OmniActionBar(
        primary: OmniButton(
          key: const ValueKey('tests-run'),
          label: _running ? 'Running' : 'Run tests',
          icon: OmniIcons.play,
          onPressed:
              _running || (checked?.isEmpty ?? true) || p?.trusted != true
              ? null
              : () => unawaited(_run()),
        ),
        missing: checked?.isEmpty ?? false
            ? 'Give a requirement a check on the Plan page first.'
            : null,
      ),
      children: (context) => [
        if (_running) const OmniProgressBar(semanticLabel: 'Running the tests'),
        if (p != null && p.requirements.isEmpty)
          const OmniEmptyState(
            key: ValueKey('tests-none'),
            icon: Symbols.checklist_rounded,
            title: 'No requirements yet',
            message: 'Write what it must do on the Plan page, with a check.',
          ),
        if (p != null && p.requirements.isNotEmpty)
          OmniListGroup(
            children: [
              for (final (i, r) in p.requirements.indexed)
                OmniListRow(
                  key: ValueKey('test-${r.id}'),
                  icon: OmniIcons.test,
                  title: r.text,
                  subtitle: r.check == null
                      ? 'Not checked'
                      : [
                          r.words ?? '',
                          testRunsWords(r),
                          ?whyNot(r.sim),
                        ].where((s) => s.isNotEmpty).join('. '),
                  subtitleLines: 4,
                  dot: requirementDot(r.state),
                  chevron: r.check != null,
                  divider: i < p.requirements.length - 1,
                  onTap: r.check == null
                      ? null
                      : () => unawaited(
                          showBoardCheckSheet(context, ref, widget.id, r),
                        ),
                ),
            ],
          ),
      ],
    );
  }
}

/// The sheet for one test: run it in the simulator, or on the real board
/// on a port, with a meter reading, or by saying whether it was seen.
Future<void> showBoardCheckSheet(
  BuildContext context,
  WidgetRef ref,
  String projectId,
  RequirementView r,
) => SheetTemplate.show<void>(
  context,
  builder: (_) => _BoardCheckSheet(projectId: projectId, requirement: r),
);

class _BoardCheckSheet extends ConsumerStatefulWidget {
  const _BoardCheckSheet({required this.projectId, required this.requirement});

  final String projectId;
  final RequirementView requirement;

  @override
  ConsumerState<_BoardCheckSheet> createState() => _BoardCheckSheetState();
}

class _BoardCheckSheetState extends ConsumerState<_BoardCheckSheet> {
  final _reading = TextEditingController();
  List<String>? _ports;
  String? _result;

  String get _kind => '${widget.requirement.check?['kind']}';

  bool get _readsPort => _kind == 'serial' || _kind == 'plot';

  @override
  void initState() {
    super.initState();
    if (_readsPort) unawaited(_loadPorts());
  }

  @override
  void dispose() {
    _reading.dispose();
    super.dispose();
  }

  Future<void> _loadPorts() async {
    final r = await ref.read(engineClientProvider).call(SerialCalls.ports);
    if (!mounted) return;
    setState(
      () => _ports = [
        for (final p in r['ports'] as List? ?? const [])
          p is Map ? '${p['path'] ?? p['id']}' : '$p',
      ],
    );
  }

  Future<void> _run(Json args) async {
    final r = await projectCall(ref, widget.projectId, ProjectCalls.test, {
      'req': widget.requirement.id,
      ...args,
    });
    if (!mounted || r['ok'] != true) return;
    final one = (r['results'] as List).first as Map;
    setState(
      () => _result = switch (one['passed']) {
        true => 'Passed',
        false => 'Failed: ${one['why'] ?? ''}',
        _ => '${one['why'] ?? 'Waiting on you'}',
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.requirement;
    final prompt = r.check?['prompt'] as String?;
    // Reading the real board's port needs this device to reach its USB
    // serial, as the engine answers for the project's board.
    final board = ref
        .watch(projectProvider(widget.projectId))
        .value
        ?.boards
        .firstOrNull;
    final monitorWhy = board == null
        ? null
        : supportOf(ref, (
            board: board,
            target: 'board',
          )).whyNot(MakerCap.serialMonitor);
    return SheetTemplate(
      title: r.text,
      subtitle: r.words,
      banners: [
        if (_result case final s?)
          OmniBanner.info(s, key: const ValueKey('check-result')),
      ],
      children: (context) => [
        OmniButton.ghost(
          key: const ValueKey('check-sim'),
          label: 'Run it in the simulator',
          icon: OmniIcons.play,
          onPressed: () => unawaited(_run(const {})),
        ),
        const OmniSectionHeader('On the real board'),
        if (prompt != null) Text(prompt, style: OmniText.body),
        if (_readsPort) ...[
          if (monitorWhy != null)
            OmniWhyNot(
              why: monitorWhy,
              child: OmniListRow(
                key: const ValueKey('check-port-unavailable'),
                icon: OmniIcons.board,
                title: 'Read what the board prints',
                subtitle: monitorWhy,
                subtitleLines: 3,
                enabled: false,
              ),
            )
          else if (_ports == null)
            const OmniProgressBar(semanticLabel: 'Looking for ports')
          else if (_ports!.isEmpty)
            const OmniBanner.info(
              'No board is plugged in. Plug it in with a USB cable.',
            )
          else
            OmniListGroup(
              children: [
                for (final (i, port) in _ports!.indexed)
                  OmniListRow(
                    key: ValueKey('check-port-$i'),
                    icon: OmniIcons.board,
                    title: port,
                    subtitle: 'Read what it prints',
                    chevron: true,
                    divider: i < _ports!.length - 1,
                    onTap: () => unawaited(_run({'port': port})),
                  ),
              ],
            ),
        ] else if (_kind == 'meter') ...[
          OmniTextField(
            label: 'What the meter reads',
            fieldKey: const ValueKey('check-reading'),
            controller: _reading,
            kind: OmniFieldKind.number,
            unit: r.check?['measure'] == 'volts' ? 'V' : 'mA',
          ),
          OmniButton(
            key: const ValueKey('check-reading-go'),
            label: 'Check the reading',
            onPressed: () {
              final v = num.tryParse(_reading.text.trim());
              if (v != null) unawaited(_run({'reading': v}));
            },
          ),
        ] else
          Row(
            children: [
              Expanded(
                child: OmniButton(
                  key: const ValueKey('check-seen'),
                  label: 'I saw it',
                  icon: OmniIcons.check,
                  onPressed: () => unawaited(_run({'seen': true})),
                ),
              ),
              const SizedBox(width: OmniSpace.sm),
              Expanded(
                child: OmniButton.ghost(
                  key: const ValueKey('check-not-seen'),
                  label: 'It did not',
                  onPressed: () => unawaited(_run({'seen': false})),
                ),
              ),
            ],
          ),
      ],
    );
  }
}
