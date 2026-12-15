import 'package:flutter/material.dart';

import '../../../tools/calc/calc.dart';
import '../../design/design.dart';

/// One input of a calculator: its field's text and how to read it.
/// [name] starts the sentence when it does not read ("The supply voltage
/// is not a number").
class CalcInput {
  CalcInput(this.name, {this.parse = parseNumber, String text = ''})
    : controller = TextEditingController(text: text);

  final String name;
  final double? Function(String text) parse;
  final TextEditingController controller;

  double? get value => parse(controller.text);

  bool get isEmpty => controller.text.trim().isEmpty;

  /// Something is typed but it is not a number.
  bool get unreadable => !isEmpty && value == null;

  void dispose() => controller.dispose();
}

/// [solve], unless one of [inputs] does not read as a number.
CalcOutcome<T> checked<T>(
  List<CalcInput> inputs,
  CalcOutcome<T> Function() solve,
) {
  for (final input in inputs) {
    if (input.unreadable) {
      return CalcOutcome.problem('${input.name} is not a number');
    }
  }
  return solve();
}

/// A calculator field: the label carries the unit ("Supply (V)"), the
/// keyboard is numeric unless [text], and each change runs [onChanged].
class CalcField extends OmniTextField {
  const CalcField({
    super.key,
    required super.label,
    required TextEditingController super.controller,
    required ValueChanged<String> super.onChanged,
    super.hint,
    super.helper,
    bool text = false,
  }) : super(
         // A code with letters ("4n7", "01C") takes the full keyboard.
         keyboardType: text
             ? TextInputType.text
             : const TextInputType.numberWithOptions(decimal: true),
         autocorrect: false,
         textInputAction: TextInputAction.next,
       );
}

/// The answer card at the top of a calculator. A value shows as [ok]
/// builds it. A missing input shows plainly with what to enter, a problem
/// in the problem tone with what is wrong. Screen readers hear it change.
class CalcResult<T> extends StatelessWidget {
  const CalcResult({super.key, required this.outcome, required this.ok});

  final CalcOutcome<T> outcome;
  final OmniHeroCard Function(T value) ok;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    container: true,
    // In a flow of its own, so the hero takes no margin of its own: the
    // page places it.
    child: OmniFlow(
      children: [
        switch (outcome) {
          CalcOutcome(ok: true) => ok(outcome.value as T),
          CalcOutcome(:final String missing) => OmniHeroCard(
            tone: HeroTone.plain,
            title: 'No answer yet',
            subtitle: missing,
          ),
          _ => OmniHeroCard(
            tone: HeroTone.problem,
            title: 'Check the values',
            subtitle: outcome.problem,
          ),
        },
      ],
    ),
  );
}

/// A short line that says how to use a calculator.
class CalcHint extends StatelessWidget {
  const CalcHint(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: OmniText.captionOf(context));
}

/// "1 day", "98.6 days".
String countOf(String number, String one, String many) =>
    number == '1' ? '1 $one' : '$number $many';
