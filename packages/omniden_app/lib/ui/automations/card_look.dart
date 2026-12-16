import 'package:flutter/material.dart';

import '../design/design.dart';

/// The bold card colour of an automation or scene, from the colour the
/// engine stores for it (`#4D9DFF`). The stored colours are the light ones
/// of the look picker; each maps to the [OmniCardColors] colour of the same
/// hue, which white text reads on in both themes. One with no colour wears
/// teal, the colour the look picker names for it.
Color automationCardColor(String? hex) => switch (hex?.toUpperCase()) {
  '#4D9DFF' => OmniCardColors.blue,
  '#A78BFA' => OmniCardColors.violet,
  '#F472B6' => OmniCardColors.pink,
  '#FB923C' => OmniCardColors.orange,
  '#FACC15' => OmniCardColors.yellow,
  '#34D399' => OmniCardColors.green,
  '#94A3B8' => OmniCardColors.slate,
  _ => OmniCardColors.teal,
};
