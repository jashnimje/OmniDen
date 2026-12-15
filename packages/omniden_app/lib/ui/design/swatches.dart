import 'package:flutter/painting.dart';

import 'tokens.dart';

/// Colours that belong to the thing they stand for, not to the theme: a
/// light's preset colours, the colour keys printed on a real remote and
/// the badge of an app. They stay the same in the dark and the light
/// theme, so screens read them here instead of writing their own.

/// The ten colours a light offers at a tap, by name, in picker order.
abstract final class LightColours {
  static const presets = <String, Color>{
    'Red': Color(0xFFFF6B6B),
    'Orange': Color(0xFFFF9F43),
    'Yellow': Color(0xFFFFD93D),
    'Green': Color(0xFF6BCB77),
    'Cyan': Color(0xFF4DD8E6),
    'Blue': Color(0xFF4D96FF),
    'Purple': Color(0xFFB18CFF),
    'Pink': Color(0xFFFF6FB5),
    'Deep red': Color(0xFFFF0000),
    'Deep blue': Color(0xFF0000FF),
  };

  /// The opaque colour of a light's red, green and blue (each 0 to 255).
  static Color fromRgb(int r, int g, int b) =>
      Color.fromARGB(255, r.clamp(0, 255), g.clamp(0, 255), b.clamp(0, 255));
}

/// The four colour keys of a TV remote, as printed on one.
abstract final class RemoteKeyColours {
  static const red = Color(0xFFEF5350);
  static const green = Color(0xFF43A047);
  static const yellow = Color(0xFFFDD835);
  static const blue = Color(0xFF42A5F5);
}

/// An app's badge: the colour people know the app by, keyed by its
/// package, else a stable colour from [fallback] picked by the package
/// name, so the same app always wears the same colour.
abstract final class AppBadgeColours {
  static const _known = <String, Color>{
    'com.netflix.ninja': Color(0xFFE50914),
    'com.google.android.youtube.tv': Color(0xFFFF0000),
    'com.google.android.youtube.tvmusic': Color(0xFFFF0000),
    'com.google.android.youtube.tvkids': Color(0xFFFF0000),
    'com.graymatrix.did': Color(0xFF8230C6),
    'in.startv.hotstar': Color(0xFF0F1A44),
    'com.amazon.amazonvideo.livingroom': Color(0xFF1A98FF),
    'com.spotify.tv.android': Color(0xFF1DB954),
    'com.disney.disneyplus': Color(0xFF113CCF),
    'com.sonyliv': Color(0xFF2B2B2B),
  };

  static const fallback = [
    Color(0xFF8E2C2C),
    Color(0xFF1F5A99),
    Color(0xFF6A3D9A),
    Color(0xFF2E6B3A),
    Color(0xFF00695C),
    Color(0xFF8A2E5C),
    Color(0xFF5D4037),
    Color(0xFF34408F),
    Color(0xFF455A64),
  ];

  static const _light = Color(0xFFFFFFFF);
  static const _dark = Color(0xFF14171C);

  static Color of(String package) =>
      _known[package] ??
      fallback[package.codeUnits.fold<int>(
            0,
            (a, b) => (a * 31 + b) & 0x7fffffff,
          ) %
          fallback.length];

  /// The letter on [badge]: white where it meets 3 to 1 (the letter is
  /// large and bold), else near black.
  static Color letterOn(Color badge) =>
      contrastRatio(badge, _light) >= 3 ? _light : _dark;
}
