/// The release version. It matches packages/omniden_app/pubspec.yaml and
/// the release tag `v<version>`, and the release workflow refuses a tag
/// where any of the three differ.
const String omnidenEngineVersion = '1.1.0';

/// The release build number, the commit count of the tagged commit. The
/// release workflow writes it here before it builds, so it has to stay on
/// one line in this form. A local build is 0. It is never shown: it only
/// orders two builds of the same version, such as the 1.0.0 builds made
/// before every release had its own version.
const int omnidenBuild = 0;

/// What `omni --version` prints: the version alone.
String get omnidenVersionLabel => omnidenEngineVersion;
