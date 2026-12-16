import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/api/engine_client.dart';
import 'package:omniden_app/state/appearance.dart';
import 'package:omniden_app/state/providers.dart';
import 'package:omniden_app/ui/theme.dart';

import '../devices_b5/shots.dart' show loadShotFonts;

/// The screenshot harness of docs/design/ui-system-design.md (Migration
/// plan): a screen drawn with the test engine and the real fonts, at a
/// phone's 412 by 915 dp or a wider window, in the light or the dark
/// theme, compared with the golden image of the same name. A batch that
/// moves a screen updates its goldens with `flutter test --update-goldens
/// test/goldens`, and the image diff is reviewed screen by screen.

/// A phone, as the audit's emulator: 412 by 915 dp.
const phone = Size(412, 915);

/// The two wider windows list and detail pages are checked at.
const medium = Size(900, 915);
const large = Size(1280, 915);

final _frame = GlobalKey();

/// Loads the real fonts and installs the comparator, once per file.
void setUpGoldens() {
  setUpAll(() async {
    await loadShotFonts();
    final local = goldenFileComparator as LocalFileComparator;
    goldenFileComparator = TolerantComparator(
      local.basedir.resolve('x.dart'),
      tolerance: goldenTolerance,
    );
  });
}

/// How far an image may differ from its golden, as a share of its pixels.
/// The goldens are recorded on a developer Mac. A CI runner's macOS draws
/// the same text with its own font smoothing, measured at 0.05 to 0.48 %
/// of the pixels across every golden, so CI allows 0.75 %. A real layout
/// change moves far more, and the strict check stays on the Mac.
final goldenTolerance = Platform.environment['CI'] == 'true' ? 0.0075 : 0.0005;

/// Passes an image that differs from its golden by less than [tolerance]
/// of its pixels: antialiasing can shift by a pixel between machines
/// while a real layout change moves thousands.
class TolerantComparator extends LocalFileComparator {
  TolerantComparator(super.testFile, {this.tolerance = 0.0005});

  final double tolerance;

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final result = await GoldenFileComparator.compareLists(
      imageBytes,
      await getGoldenBytes(golden),
    );
    if (result.passed || result.diffPercent <= tolerance) {
      result.dispose();
      return true;
    }
    final error = await generateFailureOutput(result, golden, basedir);
    result.dispose();
    throw FlutterError(error);
  }
}

/// Sets the window to [size] dp at density 1, the phone's [brightness]
/// and its text size, for this test only.
void _window(
  WidgetTester tester,
  Size size,
  Brightness brightness,
  double textScale,
) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher
    ..platformBrightnessTestValue = brightness
    ..textScaleFactorTestValue = textScale;
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher
      ..platformBrightnessTestValue = Brightness.dark
      ..clearTextScaleFactorTestValue();
  });
}

List<Override> _quietAppearance() => [
  appearanceStoreProvider.overrideWithValue(MemoryAppearanceStore()),
  wallpaperSchemeProvider.overrideWith((ref) async => null),
  wallpaperLightSchemeProvider.overrideWith((ref) async => null),
];

/// [page] pushed over a plain root (or as the root, a tab's screen, when
/// not [pushed]), with the app's theme, in a frame [expectGolden]
/// captures. Without [settle] it only pumps, for a page whose engine
/// answers outside fake time.
Future<void> pumpGoldenScreen(
  WidgetTester tester,
  EngineClient engine,
  Widget page, {
  Size size = phone,
  Brightness brightness = Brightness.dark,
  double textScale = 1,
  bool pushed = true,
  List<Override> overrides = const [],
  bool settle = true,
}) async {
  _window(tester, size, brightness, textScale);
  await tester.pumpWidget(
    RepaintBoundary(
      key: _frame,
      child: ProviderScope(
        overrides: [
          engineConnectionProvider.overrideWithValue(engine),
          ..._quietAppearance(),
          ...overrides,
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: _withRobotoButtons(omniTheme(brightness: Brightness.light)),
          darkTheme: _withRobotoButtons(omniTheme()),
          themeMode: brightness == Brightness.light
              ? ThemeMode.light
              : ThemeMode.dark,
          scaffoldMessengerKey: messengerKey,
          home: pushed ? _Root(page: page) : page,
        ),
      ),
    ),
  );
  await tester.pump();
  // A page that waits on a real engine settles in its own test, outside
  // fake time.
  if (settle) await tester.pumpAndSettle();
}

/// Compares the frame with `test/goldens/<name>.png`.
Future<void> expectGolden(String name) =>
    expectLater(find.byKey(_frame), matchesGoldenFile('$name.png'));

class _Root extends StatefulWidget {
  const _Root({required this.page});

  final Widget page;

  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => widget.page));
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: SizedBox.shrink());
}

/// A button's label style names no font family, so the test font would
/// draw it as boxes. The goldens give it Roboto, the phone's font.
ThemeData _withRobotoButtons(ThemeData t) {
  WidgetStatePropertyAll<TextStyle> roboto(TextStyle s) =>
      WidgetStatePropertyAll(s.copyWith(fontFamily: 'Roboto'));
  return t.copyWith(
    filledButtonTheme: FilledButtonThemeData(
      style: t.filledButtonTheme.style?.copyWith(
        textStyle: roboto(OmniText.button),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: t.outlinedButtonTheme.style?.copyWith(
        textStyle: roboto(OmniText.button),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: t.textButtonTheme.style?.copyWith(
        textStyle: roboto(OmniText.label),
      ),
    ),
  );
}
