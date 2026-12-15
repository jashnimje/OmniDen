import 'package:flutter/painting.dart';

/// The colours round a device's own screen picture (the TV mirror): the
/// black of a screen, the same in both themes, since the picture is the
/// device's and not the app's.
abstract final class ScreenColors {
  /// Behind the picture, before it arrives and round its edges.
  static const picture = Color(0xFF000000);

  /// An icon or a line on that black, at 54 %.
  static const onPicture = Color(0x8AFFFFFF);
}
