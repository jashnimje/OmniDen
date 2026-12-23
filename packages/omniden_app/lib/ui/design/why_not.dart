import 'package:flutter/material.dart';

/// A control greyed for a reason the engine gave: the reason is its
/// tooltip, it is read out as the control's hint, and a tap on the greyed
/// control says it. With no [why] the control is as it was.
class OmniWhyNot extends StatelessWidget {
  const OmniWhyNot({super.key, required this.why, required this.child});

  /// Why the control does nothing here, in one line. Null when it works.
  final String? why;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final why = this.why;
    if (why == null) return child;
    void explain() => explainWhyNot(context, why);
    return Tooltip(
      message: why,
      child: MergeSemantics(
        child: Semantics(
          hint: why,
          onTap: explain,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: explain,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Says [why] a control is greyed, in a snack bar.
void explainWhyNot(BuildContext context, String why) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(why, key: const ValueKey('omni-why-not'))),
    );
}
