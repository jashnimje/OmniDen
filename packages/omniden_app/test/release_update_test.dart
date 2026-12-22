import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/service/app_update.dart';
import 'package:omniden_app/ui/settings/whats_new.dart'
    show appVersion, releaseNotes;
import 'package:omniden_engine/omniden_engine.dart' show omnidenEngineVersion;

/// The release workflow, the changelog and the in-app update check agree.
/// Every release has its own version: the tag is `v<version>`, the version
/// is the same in the app, the engine and the changelog, and a phone on any
/// older version is offered the new one. The workflow is read from
/// .github/workflows/release.yml, so a change there that would break a
/// release or the update shows here.
void main() {
  final workflow = File('../../.github/workflows/release.yml')
      .readAsStringSync();
  final changelog = File('../../CHANGELOG.md').readAsStringSync();

  /// The release as GitHub's latest-release API gives it for [version],
  /// with the body line, name and asset name the workflow writes.
  Map<String, Object?> release(String version, int build) {
    final line = RegExp(r'<!-- omniden-release: version=@V@ build=@BUILD@ -->')
        .firstMatch(workflow)!
        .group(0)!;
    final body = line
        .replaceAll('@V@', version)
        .replaceAll('@BUILD@', '$build');
    final apk = 'omniden-$version-android.apk';
    const download = 'https://github.com/jashnimje/OmniDen/releases/download';
    return {
      'tag_name': 'v$version',
      'name': 'Omni Den $version',
      'html_url': 'https://github.com/jashnimje/OmniDen/releases/tag/v1',
      'body': 'Omni Den $version.\n\n$body\n',
      'assets': [
        {
          'name': apk,
          'size': 1,
          'browser_download_url': '$download/v$version/$apk',
        },
        {
          'name': 'SHA256SUMS',
          'size': 1,
          'browser_download_url': '$download/v$version/SHA256SUMS',
        },
      ],
    };
  }

  /// CHANGELOG.md's sections, newest first: `## <version> - <date>` and
  /// one `- ` line per note.
  List<({String version, String date, List<String> notes})> sections() {
    final out = <({String version, String date, List<String> notes})>[];
    for (final line in changelog.split('\n')) {
      final head = RegExp(r'^## (\S+) - (.+)$').firstMatch(line);
      if (head != null) {
        out.add((version: head[1]!, date: head[2]!, notes: <String>[]));
      } else if (line.startsWith('- ') && out.isNotEmpty) {
        out.last.notes.add(line.substring(2));
      }
    }
    return out;
  }

  test('the app, the engine, pubspec and the changelog name one version', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('\nversion: $appVersion\n'));
    expect(omnidenEngineVersion, appVersion);
    expect(sections().first.version, appVersion);
    expect(releaseNotes.first.version, appVersion);
  });

  test('the changelog and the in-app notes are the same text', () {
    final fromFile = sections();
    expect(
      [for (final s in fromFile) s.version],
      [for (final r in releaseNotes) r.version],
    );
    for (final (i, r) in releaseNotes.indexed) {
      expect(fromFile[i].date, r.date, reason: r.version);
      expect(fromFile[i].notes, r.notes, reason: r.version);
    }
  });

  test('versions only go up, one release each', () {
    final versions = [for (final r in releaseNotes) r.version];
    expect(versions.toSet(), hasLength(versions.length));
    for (var i = 1; i < versions.length; i++) {
      expect(
        compareVersions(versions[i - 1], versions[i]),
        greaterThan(0),
        reason: '${versions[i - 1]} after ${versions[i]}',
      );
    }
  });

  test('the workflow publishes only a tag that matches the version', () {
    // The tag is v<version>, checked against pubspec, the engine and the
    // changelog before anything builds.
    expect(workflow, contains(r'[ "$GITHUB_REF_NAME" = "v$version" ]'));
    expect(workflow, contains('omnidenEngineVersion'));
    expect(workflow, contains('CHANGELOG.md'));
    expect(
      workflow,
      contains(r'name: Omni Den ${{ needs.meta.outputs.version }}'),
    );
    expect(workflow, isNot(contains(r'(build ${{')));
    expect(workflow, isNot(contains('-build.')));
    // The build number stays internal: the Android version code and the
    // same-version order.
    expect(workflow, contains(r'build=$(git rev-list --count HEAD)'));
    expect(workflow, contains(r'"dist/omniden-$V-android.apk"'));
    expect(workflow, contains(r'--split-per-abi --build-number "$BUILD"'));
  });

  test('the new version is offered to every phone on an older one', () {
    final next = ReleaseInfo.fromGitHub(release(appVersion, 80));
    expect(next.version, appVersion);
    expect(next.label, appVersion);
    expect(next.apkName, 'omniden-$appVersion-android.apk');
    expect(next.sums, isNotNull);
    // The phones in use run 1.0.0 builds 52 to 70, version codes 2052 to
    // 2070, and a build that has no stamped build reads it from the code.
    for (final versionCode in [2052, 2054, 2070]) {
      for (final installed in [
        InstalledApp(version: '1.0.0', build: versionCode - 2000),
        InstalledApp(
          version: '1.0.0',
          build: buildFromVersionCode(versionCode),
        ),
      ]) {
        expect(next.isNewerThan(installed), isTrue, reason: '$versionCode');
      }
    }
  });

  test('the version the phone already has is not offered again', () {
    final same = ReleaseInfo.fromGitHub(release(appVersion, 80));
    expect(
      same.isNewerThan(const InstalledApp(version: appVersion, build: 80)),
      isFalse,
    );
    // A local build knows no build number: the version alone decides.
    expect(
      same.isNewerThan(const InstalledApp(version: appVersion, build: 0)),
      isFalse,
    );
    final older = ReleaseInfo.fromGitHub(release('1.0.0', 70));
    expect(
      older.isNewerThan(const InstalledApp(version: appVersion, build: 80)),
      isFalse,
    );
  });
}
