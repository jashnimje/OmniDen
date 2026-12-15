import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/design.dart';

/// The six letters and digits a TV shows while it pairs, as the TV's
/// remote protocol takes them: 0 to 9 and A to F.
final pairingCodePattern = RegExp(r'^[0-9A-F]{6}$');

/// Whether [text] is a whole pairing code.
bool isPairingCode(String text) =>
    pairingCodePattern.hasMatch(text.trim().toUpperCase());

/// The box the TV's pairing code is typed into. It opens with the keyboard
/// up, takes only the characters a code can hold, and shows them in
/// capitals the way the TV does.
class PairingCodeField extends StatelessWidget {
  const PairingCodeField({
    super.key,
    required this.controller,
    required this.onChanged,
    this.onSubmitted,
    this.tvName = 'the TV',
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onSubmitted;
  final String tvName;

  @override
  Widget build(BuildContext context) => OmniTextField(
    label: 'Code on $tvName',
    fieldKey: const ValueKey('pair-code'),
    controller: controller,
    autofocus: true,
    autocorrect: false,
    enableSuggestions: false,
    maxLength: 6,
    textCapitalization: TextCapitalization.characters,
    keyboardType: TextInputType.visiblePassword,
    textInputAction: TextInputAction.done,
    inputFormatters: [
      FilteringTextInputFormatter.allow(RegExp('[0-9a-fA-F]')),
      _UpperCase(),
    ],
    // The code reads at a glance, letter by letter, as the TV shows it.
    style: OmniText.reading.copyWith(letterSpacing: OmniSpace.sm),
    textAlign: TextAlign.center,
    hint: 'A1B2C3',
    helper: 'Six letters and digits',
    onChanged: onChanged,
    onSubmitted: onSubmitted,
  );
}

class _UpperCase extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) => newValue.copyWith(text: newValue.text.toUpperCase());
}
