/// The steps the project pages share: sending a project command and
/// reading the project again, opening a project, and the platform's photo
/// picker and share sheet, which tests stand in for.
library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../state/providers.dart';
import 'project_data.dart';
import 'project_page.dart';

/// Sends [command] for project [id] and reads everything it can change
/// again. A failure has already shown as a message. The container is taken
/// before the call, so a page that closes while the engine answers is fine.
Future<Json> projectCall(
  WidgetRef ref,
  String id,
  String command, [
  Json args = const {},
]) => projectCallIn(containerOf(ref), id, command, args);

/// [projectCall] for a caller that took its container before an await.
Future<Json> projectCallIn(
  ProviderContainer container,
  String id,
  String command, [
  Json args = const {},
]) async {
  final r = await callClient(container.read(engineClientProvider), command, {
    'id': id,
    ...args,
  });
  refreshProjectIn(container, id);
  return r;
}

/// The provider container behind [ref]. Take it before an await: after one
/// the widget may be gone, and [ref] with it.
ProviderContainer containerOf(WidgetRef ref) =>
    ProviderScope.containerOf(ref.context, listen: false);

/// Opens project [id]'s page.
Future<void> openProject(BuildContext context, String id) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => ProjectPage(id: id)));

/// A photo the maker picked: its bytes and its file name.
typedef PickedPhoto = ({List<int> bytes, String name});

/// Picks one photo: the phone's photos, or a file on a computer. Null when
/// the maker cancels. Tests stand in for it.
final projectPhotoPickerProvider = Provider<Future<PickedPhoto?> Function()>(
  (ref) => () async {
    final files = await FilePicker.pickFiles(type: FileType.image);
    final f = files.firstOrNull;
    if (f == null) return null;
    final path = f.path;
    if (path == null) return null;
    final bytes = await File(path).readAsBytes();
    return (bytes: bytes, name: f.name);
  },
);

/// Picks a project zip or a circuit file and gives its bytes and name.
/// Tests stand in for it.
final projectFilePickerProvider = Provider<Future<PickedPhoto?> Function()>(
  (ref) => () async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['zip', 'json', 'yaml', 'yml'],
    );
    final f = files.firstOrNull;
    if (f == null) return null;
    final path = f.path;
    if (path == null) return null;
    final bytes = await File(path).readAsBytes();
    return (bytes: bytes, name: f.name);
  },
);

/// Saves [bytes] as [name] in a temporary folder and opens the share sheet
/// for it, to save or send with any app. Tests stand in for it.
final projectShareProvider =
    Provider<Future<void> Function(List<int> bytes, String name, String mime)>(
      (ref) => (bytes, name, mime) async {
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/$name');
        await file.writeAsBytes(bytes, flush: true);
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(file.path, mimeType: mime)],
            subject: name,
          ),
        );
      },
    );
