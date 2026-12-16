import 'package:flutter/material.dart';

import '../design/design.dart';

/// The step that gets a device ready, drawn rather than only written: a
/// bulb switched off and on three times, or a bridge's button pressed.
class ResetDrawing extends StatelessWidget {
  const ResetDrawing({super.key, required this.bridge});

  /// A bridge's button, else a bulb switched off and on.
  final bool bridge;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final steps = bridge
        ? const [
            (OmniIcons.zigbee, false, 'Find the button'),
            (OmniIcons.power, true, 'Press it once'),
          ]
        : const [
            (OmniIcons.power, false, 'Off'),
            (OmniIcons.power, true, 'On'),
            (OmniIcons.power, false, 'Off'),
            (OmniIcons.power, true, 'On'),
            (OmniIcons.power, false, 'Off'),
            (OmniIcons.power, true, 'On'),
          ];
    return Semantics(
      key: const ValueKey('reset-drawing'),
      container: true,
      label: bridge
          ? 'Press the button on the bridge once'
          : 'Switch it off and on three times, a second each, at the wall',
      child: ExcludeSemantics(
        child: OmniCard(
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: OmniGap.inline,
            runSpacing: OmniGap.inline,
            children: [
              for (final (icon, on, label) in steps)
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OmniIconBox(icon: icon, on: on),
                    const SizedBox(height: OmniGap.text),
                    Text(
                      label,
                      style: OmniText.bodyMedium.copyWith(color: palette.muted),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
