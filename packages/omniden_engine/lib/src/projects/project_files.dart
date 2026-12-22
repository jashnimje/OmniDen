/// A project as one zip, the file `project.export` writes and
/// `project.import` reads: the project file, the circuit, a diagram.json,
/// each code version as a numbered sketch folder, the build log as
/// markdown with its photos, the parts and order lists as CSV and a README,
/// all in one folder named after the project, so it can be published as
/// it is.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'project.dart';
import 'project_store.dart';
import 'zip.dart';

/// What `project.json` says it is.
const projectFileFormat = 'omniden-project';
const projectFileVersion = 1;

String _slug(String name) {
  final s = name
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return s.isEmpty ? 'project' : s;
}

/// The sketch folder of code version [n]: `version_01`, as the Arduino
/// tools want a folder and its sketch to share a name.
String codeFolder(int n) => 'version_${n.toString().padLeft(2, '0')}';

class ProjectFiles {
  ProjectFiles({
    required this.project,
    required this.versions,
    this.circuitText,
    this.diagramText,
    this.photos = const {},
    this.partsCsv = '',
    this.orderCsv = '',
    this.checkWords = const {},
    this.stageTitle = '',
  });

  /// Reads a zip [ProjectFiles.zip] wrote. Throws [FormatException] when
  /// it is not one.
  factory ProjectFiles.unzip(List<int> bytes) {
    final List<ZipEntry> entries;
    try {
      entries = readZip(bytes);
    } on ZipFormatException catch (e) {
      throw FormatException(e.message);
    }
    final manifest = entries
        .where(
          (e) => e.path == 'project.json' || e.path.endsWith('/project.json'),
        )
        .fold<ZipEntry?>(
          null,
          (best, e) =>
              best == null || e.path.length < best.path.length ? e : best,
        );
    if (manifest == null) {
      throw const FormatException('it has no project.json');
    }
    final root = manifest.path.substring(
      0,
      manifest.path.length - 'project.json'.length,
    );
    final byPath = {
      for (final e in entries)
        if (e.path.startsWith(root)) e.path.substring(root.length): e,
    };
    final Object? json;
    try {
      json = jsonDecode(manifest.text);
    } on FormatException {
      throw const FormatException('its project.json is not JSON');
    }
    if (json is! Map ||
        json['format'] != projectFileFormat ||
        json['project'] is! Map) {
      throw const FormatException(
        'its project.json is not an Omni Den project',
      );
    }
    if ((json['version'] as num? ?? 0) > projectFileVersion) {
      throw const FormatException(
        'it was written by a newer Omni Den: update this one to open it',
      );
    }
    final project = Project.fromJson({
      ...(json['project'] as Map).cast<String, Object?>(),
      'id': 'import',
    });
    final versions = <CodeVersion>[];
    for (final v in (json['code'] as List? ?? const [])) {
      if (v is! Map || v['number'] is! int) continue;
      final n = v['number'] as int;
      final folder = codeFolder(n);
      final file = byPath['code/$folder/$folder.ino'];
      if (file == null) continue;
      versions.add(
        CodeVersion.fromJson({
          ...v.cast<String, Object?>(),
          'source': file.text,
        }),
      );
    }
    return ProjectFiles(
      project: project,
      versions: versions,
      circuitText: byPath['circuit.json']?.text,
      diagramText: byPath['diagram.json']?.text,
      photos: {
        for (final MapEntry(:key, :value) in byPath.entries)
          if (key.startsWith('photos/') && !key.substring(7).contains('/'))
            key.substring(7): value.bytes,
      },
      partsCsv: byPath['parts.csv']?.text ?? '',
      orderCsv: byPath['order.csv']?.text ?? '',
    );
  }

  final Project project;
  final List<CodeVersion> versions;
  final String? circuitText;
  final String? diagramText;

  /// Each photo's bytes, by its file name.
  final Map<String, List<int>> photos;
  final String partsCsv;
  final String orderCsv;

  /// Each requirement's check in words, by its id, for the README.
  final Map<String, String> checkWords;
  final String stageTitle;

  /// The folder everything sits in, named after the project.
  String get folderName => _slug(project.name);

  /// The project file: the project without what only this home knows (its
  /// id, its circuit's id, the device it became), and the code versions
  /// without their source, which sits in each version's folder.
  String projectJson() {
    final doc = project.toJson()
      ..remove('id')
      ..remove('circuit')
      ..remove('homeDevice');
    return const JsonEncoder.withIndent('  ').convert({
      'format': projectFileFormat,
      'version': projectFileVersion,
      'project': doc,
      'code': [
        for (final v in versions)
          {
            ...v.toJson()..remove('lines'),
            'folder': 'code/${codeFolder(v.number)}',
          },
      ],
    });
  }

  /// The build log, newest last, each photo linked beside its entry.
  String logMarkdown() {
    final b = StringBuffer('# ${project.name}: build log\n');
    for (final e in project.log) {
      b
        ..writeln()
        ..writeln('## ${e.at.length >= 10 ? e.at.substring(0, 10) : e.at}')
        ..writeln()
        ..writeln(e.text);
      for (final ph in e.photos) {
        b
          ..writeln()
          ..writeln('![${ph.caption ?? ph.file}](photos/${ph.file})');
      }
    }
    return b.toString();
  }

  /// A README from the goal, the requirements and the log.
  String readme() {
    final b = StringBuffer('# ${project.name}\n');
    if (project.goal.trim().isNotEmpty) {
      b
        ..writeln()
        ..writeln(project.goal.trim());
    }
    b
      ..writeln()
      ..writeln('Board: ${project.boards.join(', ')}. Stage: $stageTitle.');
    if (project.requirements.isNotEmpty) {
      b
        ..writeln()
        ..writeln('## What it must do')
        ..writeln();
      for (final r in project.requirements) {
        final state = r.check == null
            ? 'not checked yet'
            : r.board?.passed == true
            ? 'passes on the real board'
            : r.sim?.passed == true
            ? 'passes in the simulator'
            : 'not passing yet';
        b.writeln('- ${r.text} ($state)');
        if (checkWords[r.id] case final w?) b.writeln('  - Check: $w');
      }
    }
    b
      ..writeln()
      ..writeln('## In this folder')
      ..writeln()
      ..writeln('- `circuit.json`: the circuit, for Omni Den')
      ..writeln('- `diagram.json`: the same circuit for other simulators')
      ..writeln('- `code/`: every code version, one sketch folder each')
      ..writeln(
        '- `parts.csv` and `order.csv`: the parts, and what is still to buy',
      )
      ..writeln('- `log.md`: the build log, with its photos in `photos/`');
    if (project.licence case final l?) {
      b
        ..writeln()
        ..writeln('## Licence')
        ..writeln()
        ..writeln(projectLicences[l]);
    }
    final notes = project.log.where((e) => e.milestone == null).toList();
    if (notes.isNotEmpty) {
      b
        ..writeln()
        ..writeln('## Notes from the build')
        ..writeln();
      for (final e in notes) {
        b.writeln('- ${e.text.split('\n').first}');
      }
    }
    return b.toString();
  }

  /// Every file, by its path inside the project's folder.
  List<ZipEntry> entries() {
    final dir = '$folderName/';
    return [
      ZipEntry.text('${dir}project.json', projectJson()),
      ZipEntry.text('${dir}README.md', readme()),
      if (circuitText case final t?) ZipEntry.text('${dir}circuit.json', t),
      if (diagramText case final t?) ZipEntry.text('${dir}diagram.json', t),
      for (final v in versions)
        ZipEntry.text(
          '${dir}code/${codeFolder(v.number)}/${codeFolder(v.number)}.ino',
          v.source,
        ),
      ZipEntry.text('${dir}log.md', logMarkdown()),
      for (final MapEntry(:key, :value)
          in (photos.entries.toList()..sort((a, b) => a.key.compareTo(b.key))))
        ZipEntry('${dir}photos/$key', value),
      ZipEntry.text('${dir}parts.csv', partsCsv),
      ZipEntry.text('${dir}order.csv', orderCsv),
    ];
  }

  Uint8List zip() => writeZip(entries());
}
