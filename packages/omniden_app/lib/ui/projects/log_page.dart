/// A project's build log: dated entries, newest first, each with its notes
/// and photos. The app writes a line by itself at each milestone, and the
/// maker writes the rest. Photos stay on this device and in the backup.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../api/project_calls.dart';
import '../../state/providers.dart';
import '../design/design.dart';
import 'project_actions.dart';
import 'photo_convert.dart';
import 'project_data.dart';

/// One photo's bytes.
final projectPhotoProvider = FutureProvider.autoDispose
    .family<Uint8List, ({String id, String photo})>((ref, key) async {
      final r = await ref.read(engineClientProvider).call(ProjectCalls.photo, {
        'id': key.id,
        'photo': key.photo,
      });
      if (r['ok'] != true) throw ProjectFailure(errorMessage(r));
      return base64Decode('${r['data']}');
    });

class LogPage extends ConsumerWidget {
  const LogPage({super.key, required this.id});

  final String id;

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final container = containerOf(ref);
    final text = await showPromptSheet(
      context,
      title: 'New log entry',
      label: 'What happened',
      action: 'Add',
    );
    if (text == null || text.isEmpty) return;
    await projectCallIn(container, id, ProjectCalls.logAdd, {'text': text});
  }

  Future<void> _photo(WidgetRef ref, LogEntryView e) async {
    final container = containerOf(ref);
    final picked = await container.read(projectPhotoPickerProvider)();
    if (picked == null) return;
    // A HEIC photo from a phone is JPEG before it goes to the engine.
    final Uint8List bytes;
    try {
      bytes = await photoForEngine(
        container.read(photoConverterProvider),
        picked.bytes,
      );
    } on PhotoConvertException catch (err) {
      showMessage(err.message);
      return;
    }
    await projectCallIn(container, id, ProjectCalls.photoAdd, {
      'entry': e.id,
      'data': base64Encode(bytes),
    });
  }

  Future<void> _more(
    BuildContext context,
    WidgetRef ref,
    LogEntryView e,
    String choice,
  ) async {
    final container = containerOf(ref);
    if (choice == 'photo') return _photo(ref, e);
    if (choice == 'edit') {
      final text = await showPromptSheet(
        context,
        title: 'Change the entry',
        label: 'What happened',
        initial: e.text,
      );
      if (text == null || text.isEmpty) return;
      await projectCallIn(container, id, ProjectCalls.logSet, {
        'entry': e.id,
        'text': text,
      });
      return;
    }
    final yes = await confirm(
      context,
      title: 'Remove this entry?',
      body: e.photos.isEmpty
          ? e.text
          : '${e.text}\nIts ${e.photos.length} photos are deleted too.',
      action: 'Remove',
      destructive: true,
    );
    if (yes) {
      await projectCallIn(container, id, ProjectCalls.logRemove, {
        'entry': e.id,
      });
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(projectProvider(id));
    final entries = (value.value?.log ?? const <LogEntryView>[]).reversed
        .toList();
    return ListPage(
      title: 'Build log',
      state: OmniLoad.of(
        value,
        onRetry: () => ref.invalidate(projectProvider(id)),
        error: 'The build log did not load.',
      ),
      actions: [
        OmniIconAction(
          key: const ValueKey('log-add'),
          icon: OmniIcons.add,
          label: 'Add an entry',
          onPressed: () => unawaited(_add(context, ref)),
        ),
      ],
      children: (context) => [
        for (final e in entries)
          OmniCard(
            key: ValueKey('log-${e.id}'),
            title: e.day,
            trailing: PopupMenuButton<String>(
              key: ValueKey('log-more-${e.id}'),
              tooltip: 'More for this entry',
              icon: const Icon(OmniIcons.more),
              onSelected: (v) => unawaited(_more(context, ref, e, v)),
              itemBuilder: (_) => [
                const PopupMenuItem(
                  key: ValueKey('log-photo'),
                  value: 'photo',
                  child: Text('Add a photo'),
                ),
                if (!e.byItself)
                  const PopupMenuItem(
                    key: ValueKey('log-edit'),
                    value: 'edit',
                    child: Text('Change the words'),
                  ),
                const PopupMenuItem(
                  key: ValueKey('log-remove'),
                  value: 'remove',
                  child: Text('Remove'),
                ),
              ],
            ),
            child: OmniFlow(
              children: [
                Text(e.text, style: OmniText.body),
                if (e.photos.isNotEmpty)
                  Wrap(
                    spacing: OmniSpace.sm,
                    runSpacing: OmniSpace.sm,
                    children: [
                      for (final ph in e.photos)
                        _Thumb(projectId: id, photo: ph),
                    ],
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// A thumbnail is two of the widest gaps square: four to a phone's row.
const _thumbSize = OmniSpace.xxl * 2;

/// A photo of an entry, small, opening the photo page.
class _Thumb extends ConsumerWidget {
  const _Thumb({required this.projectId, required this.photo});

  final String projectId;
  final Json photo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pid = '${photo['id']}';
    final bytes = ref.watch(projectPhotoProvider((id: projectId, photo: pid)));
    final caption = photo['caption'] as String?;
    return Semantics(
      button: true,
      label: caption ?? 'Photo',
      child: OmniTapTarget(
        key: ValueKey('log-thumb-$pid'),
        onTap: () => unawaited(
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => PhotoPage(projectId: projectId, photo: photo),
            ),
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(OmniShape.md),
          child: SizedBox.square(
            dimension: _thumbSize,
            child: switch (bytes.value) {
              final b? => Image.memory(
                b,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) =>
                    const Icon(Symbols.broken_image_rounded),
              ),
              null => ColoredBox(
                color: OmniPalette.of(context).raised,
                child: const Icon(Symbols.image_rounded),
              ),
            },
          ),
        ),
      ),
    );
  }
}

/// One photo, as large as the screen allows, with Remove.
class PhotoPage extends ConsumerWidget {
  const PhotoPage({super.key, required this.projectId, required this.photo});

  final String projectId;
  final Json photo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pid = '${photo['id']}';
    final bytes = ref.watch(projectPhotoProvider((id: projectId, photo: pid)));
    return DetailPage(
      title: photo['caption'] as String? ?? 'Photo',
      state: OmniLoad.of(bytes, error: 'The photo did not load.'),
      actions: [
        OmniIconAction(
          key: const ValueKey('photo-remove'),
          icon: OmniIcons.delete,
          label: 'Remove the photo',
          onPressed: () async {
            final container = containerOf(ref);
            final yes = await confirm(
              context,
              title: 'Remove this photo?',
              body: 'It is deleted from this device and from the next backup.',
              action: 'Remove',
              destructive: true,
            );
            if (!yes) return;
            await projectCallIn(
              container,
              projectId,
              ProjectCalls.photoRemove,
              {'photo': pid},
            );
            if (context.mounted) Navigator.of(context).pop();
          },
        ),
      ],
      children: (context) => [
        if (bytes.value case final b?)
          Image.memory(
            b,
            key: const ValueKey('photo-image'),
            fit: BoxFit.contain,
            semanticLabel: photo['caption'] as String? ?? 'Photo',
            errorBuilder: (_, _, _) => const OmniEmptyState(
              icon: Symbols.broken_image_rounded,
              title: 'This device cannot show this photo',
              compact: true,
            ),
          ),
      ],
    );
  }
}
