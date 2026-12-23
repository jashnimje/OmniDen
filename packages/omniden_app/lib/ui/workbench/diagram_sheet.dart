/// Bringing a circuit in from a file, and writing one out as the
/// diagram.json format online simulators use. The engine does the work
/// (`sim.import`, `sim.export`); this asks for the file and shows what could
/// not be carried over exactly, before the circuit opens.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/sim_diagram_calls.dart';
import '../../state/providers.dart';
import '../automations/share_automation.dart'
    show pickSharedFileProvider, shareOutProvider;
import '../design/design.dart';
import 'workbench_list_page.dart' show workbenchListProvider;
import 'workbench_page.dart';

/// The workbench menu's two entries, by their menu values.
const importCircuitMenu = 'import-circuit';
const exportDiagramMenu = 'export-diagram';

/// The workbench menu's import and export entries.
List<PopupMenuEntry<String>> diagramMenuItems() => const [
  PopupMenuItem(
    key: ValueKey('workbench-more-import'),
    value: importCircuitMenu,
    child: Text('Import a circuit'),
  ),
  PopupMenuItem(
    key: ValueKey('workbench-more-export'),
    value: exportDiagramMenu,
    child: Text('Export as diagram.json'),
  ),
];

/// Asks for a circuit file, imports it as a new circuit, shows what the
/// import could not carry over, and opens the circuit.
Future<void> importCircuit(BuildContext context, WidgetRef ref) async {
  final container = containerOf(ref);
  final id = await SheetTemplate.show<String>(
    context,
    builder: (_) => const ImportCircuitSheet(),
  );
  if (id == null || !context.mounted) return;
  container.invalidate(workbenchListProvider);
  await ToolPage.open<void>(context, (_) => WorkbenchPage(id: id));
  container.invalidate(workbenchListProvider);
}

/// Writes circuit [id] as diagram.json and shares or saves the file,
/// first showing what the format could not carry, when anything.
Future<void> exportDiagramJson(
  BuildContext context,
  WidgetRef ref,
  String id,
  String name,
) async {
  final r = await ref
      .read(engineClientProvider)
      .call(SimDiagramCalls.export, SimDiagramCalls.exportArgs(id));
  if (!context.mounted) return;
  if (r['ok'] != true) {
    showMessage(errorMessage(r));
    return;
  }
  final warnings = SimDiagramCalls.warnings(r);
  if (warnings.isNotEmpty) {
    final go = await SheetTemplate.show<bool>(
      context,
      builder: (c) => SheetTemplate(
        title: 'Export as diagram.json',
        subtitle: 'Some of the circuit has no place in diagram.json.',
        primaryLabel: 'Share the file',
        primaryKey: const ValueKey('diagram-export-share'),
        onPrimary: () => Navigator.of(c).pop(true),
        secondaryLabel: 'Cancel',
        onSecondary: () => Navigator.of(c).pop(false),
        children: (_) => _warningRows(warnings, 'diagram-export-warning'),
      ),
    );
    if (go != true || !context.mounted) return;
  }
  await ref.read(shareOutProvider)(
    fileName: 'diagram.json',
    text: '${r['text']}',
    asFile: true,
    subject: '$name as diagram.json',
  );
}

List<Widget> _warningRows(List<String> warnings, String key) => [
  for (final (i, w) in warnings.indexed)
    OmniListRow(
      key: ValueKey('$key-$i'),
      icon: OmniIcons.warning,
      title: w,
      divider: i < warnings.length - 1,
    ),
];

/// Takes a diagram.json or circuit file, chosen or pasted, and imports it.
/// Pops with the new circuit's id once the learner has seen what could not
/// be carried over.
class ImportCircuitSheet extends ConsumerStatefulWidget {
  const ImportCircuitSheet({super.key});

  @override
  ConsumerState<ImportCircuitSheet> createState() => _ImportCircuitState();
}

class _ImportCircuitState extends ConsumerState<ImportCircuitSheet> {
  final _text = TextEditingController();
  var _busy = false;
  String? _error;

  /// The import's reply, once made: the new circuit and its warnings.
  ({String id, String name, List<String> warnings})? _done;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final text = await ref.read(pickSharedFileProvider)();
    if (text == null || !mounted) return;
    setState(() {
      _error = text.isEmpty ? 'That file is too big to be a circuit.' : null;
      if (text.isNotEmpty) _text.text = text;
    });
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (text == null || !mounted) return;
    setState(() {
      _error = null;
      _text.text = text;
    });
  }

  Future<void> _import() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await ref
        .read(engineClientProvider)
        .call(
          SimDiagramCalls.import,
          SimDiagramCalls.importArgs(_text.text.trim()),
        );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (r['ok'] != true) {
        _error = errorMessage(r);
        return;
      }
      final c = r['circuit']! as Map;
      _done = (
        id: '${c['id']}',
        name: '${c['name']}',
        warnings: SimDiagramCalls.warnings(r),
      );
    });
    final done = _done;
    // Nothing to tell, so it opens at once.
    if (done != null && done.warnings.isEmpty) {
      Navigator.of(context).pop(done.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final done = _done;
    if (done != null) {
      return SheetTemplate(
        title: 'Imported ${done.name}',
        subtitle: done.warnings.length == 1
            ? 'One thing could not be carried over exactly.'
            : '${done.warnings.length} things could not be carried over '
                  'exactly.',
        primaryLabel: 'Open the circuit',
        primaryKey: const ValueKey('diagram-import-open'),
        onPrimary: () => Navigator.of(context).pop(done.id),
        children: (_) => _warningRows(done.warnings, 'diagram-import-warning'),
      );
    }
    final empty = _text.text.trim().isEmpty;
    return SheetTemplate(
      title: 'Import a circuit',
      subtitle:
          'A diagram.json file from an online simulator, or a circuit '
          'file. It opens as a new circuit.',
      primaryLabel: _busy ? 'Importing' : 'Import',
      primaryKey: const ValueKey('diagram-import-commit'),
      onPrimary: _busy || empty ? null : () => unawaited(_import()),
      missing: 'Choose a file, or paste it.',
      banners: [
        if (_error case final e?)
          OmniBanner.error(e, key: const ValueKey('diagram-import-error')),
      ],
      children: (context) => [
        OmniButton(
          key: const ValueKey('diagram-import-pick'),
          label: 'Choose a file',
          icon: OmniIcons.upload,
          onPressed: _busy ? null : () => unawaited(_pick()),
        ),
        OmniButton.ghost(
          key: const ValueKey('diagram-import-paste'),
          label: 'Paste',
          icon: OmniIcons.edit,
          onPressed: _busy ? null : () => unawaited(_paste()),
        ),
        OmniTextField(
          label: 'Or paste it here',
          fieldKey: const ValueKey('diagram-import-text'),
          controller: _text,
          kind: OmniFieldKind.multiline,
          autocorrect: false,
          onChanged: (_) => setState(() => _error = null),
        ),
      ],
    );
  }
}
