import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider/path_provider.dart';

/// Screenshots taken inside the app on the device, written
/// in the phone's Download folder under `OmniDen/wb-shots/`, where
/// `adb pull` reads them back after the run.
class Shots {
  Shots(this.tester);

  final WidgetTester tester;

  /// The screen as drawn now, saved as [name].png.
  Future<void> take(String name) async {
    await tester.pump();
    final view = tester.binding.renderViews.first;
    final layer = view.debugLayer! as OffsetLayer;
    final dpr = view.flutterView.devicePixelRatio;
    final bounds = Offset.zero & (view.size * dpr);
    await tester.runAsync(() async {
      final image = await layer.toImage(bounds);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final dir = Directory(
        Platform.isAndroid
            ? '/storage/emulated/0/Download/OmniDen/wb-shots'
            : '${(await getTemporaryDirectory()).path}/wb-shots',
      );
      await dir.create(recursive: true);
      await File('${dir.path}/$name.png')
          .writeAsBytes(png!.buffer.asUint8List());
    });
  }
}
