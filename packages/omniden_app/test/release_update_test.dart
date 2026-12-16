import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/service/app_update.dart';
import 'package:omniden_app/ui/settings/whats_new.dart' show appVersion;

/// The release workflow and the in-app update check agree: a release at the
/// same version with a higher build is offered to a phone on an older one.
/// The phones in use run builds 52 to 54, whose arm64 version codes are
/// 2052 to 2054. The workflow's release body, asset name and build number
/// are read from .github/workflows/release.yml, so a change there that
/// would stop the update shows here.
void main() {
  final workflow = File('../../.github/workflows/release.yml')
      .readAsStringSync();

  /// The release as GitHub's latest-release API gives it for the next tag,
  /// with the body line and asset name the workflow writes.
  Map<String, Object?> nextRelease(int build) {
    final line = RegExp(r'<!-- omniden-release: version=@V@ build=@BUILD@ -->')
        .firstMatch(workflow)!
        .group(0)!;
    final body = line
        .replaceAll('@V@', appVersion)
        .replaceAll('@BUILD@', '$build');
    final apk = 'omniden-$appVersion-android.apk';
    const download = 'https://github.com/jashnimje/OmniDen/releases/download';
    return {
      'tag_name': 'v$appVersion-build.$build',
      'name': 'Omni Den $appVersion (build $build)',
      'html_url': 'https://github.com/jashnimje/OmniDen/releases/tag/v1',
      'body': 'Omni Den $appVersion, build $build.\n\n$body\n',
      'assets': [
        {
          'name': apk,
          'size': 1,
          'browser_download_url': '$download/v$appVersion-build.$build/$apk',
        },
        {
          'name': 'SHA256SUMS',
          'size': 1,
          'browser_download_url':
              '$download/v$appVersion-build.$build/SHA256SUMS',
        },
      ],
    };
  }

  test('the workflow numbers builds by commit count and names the apk', () {
    expect(workflow, contains(r'build=$(git rev-list --count HEAD)'));
    expect(workflow, contains(r'"dist/omniden-$V-android.apk"'));
    expect(workflow, contains(r'--split-per-abi --build-number "$BUILD"'));
    // The version in the file names is the one the app says it is.
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('version: $appVersion+'));
  });

  test('1.0.0 at a higher build is offered to phones on builds 52 to 54', () {
    // main has 55 commits, so the next tag is build 55 or later.
    for (final next in [55, 61, 120]) {
      final release = ReleaseInfo.fromGitHub(nextRelease(next));
      expect(release.version, '1.0.0');
      expect(release.build, next);
      expect(release.apkName, 'omniden-1.0.0-android.apk');
      expect(release.sums, isNotNull);
      for (final versionCode in [2052, 2053, 2054]) {
        // A release build reads its stamped build. A phone that has none
        // reads it from the arm64 version code.
        for (final installed in [
          InstalledApp(version: '1.0.0', build: versionCode - 2000),
          InstalledApp(
            version: '1.0.0',
            build: buildFromVersionCode(versionCode),
          ),
        ]) {
          expect(
            release.isNewerThan(installed),
            isTrue,
            reason: 'build $next for a phone on $versionCode',
          );
        }
      }
    }
  });

  test('a build the phone already has, or an older one, is not offered', () {
    const installed = InstalledApp(version: '1.0.0', build: 54);
    for (final build in [52, 53, 54]) {
      expect(
        ReleaseInfo.fromGitHub(nextRelease(build)).isNewerThan(installed),
        isFalse,
      );
    }
  });
}
