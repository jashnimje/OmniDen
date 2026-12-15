import 'dart:async';

import 'package:flutter/material.dart';

import 'buttons.dart';
import 'card.dart';
import 'list_row.dart';
import 'tokens.dart';

/// What kind of problem an [OmniProblem] is about.
enum OmniProblemKind { notAnswering, needsPairing, needsPermission }

/// The one pattern for "this thing has a problem": the hero says what is
/// wrong in [title] and the likely [cause], one recovery button
/// ([actionLabel]) sits right under it, and the other [fixes] (find it on
/// the network, add its key) are rows in a group below. Nothing else on
/// the page repeats the problem, so there is no banner with the same
/// words.
class OmniProblem extends StatefulWidget {
  const OmniProblem({
    super.key,
    required this.title,
    required this.actionLabel,
    required this.onAction,
    this.kind = OmniProblemKind.notAnswering,
    this.cause,
    this.trailing,
    this.fixes = const [],
    this.actionKey,
    this.busyLabel,
  });

  final OmniProblemKind kind;

  /// What is wrong, in words: "Not answering", "Needs pairing".
  final String title;

  /// Why it is likely so: "It may be switched off at the wall".
  final String? cause;

  /// Where the control would be (the power button, greyed out).
  final Widget? trailing;
  final String actionLabel;

  /// The recovery step. When it returns a future and [busyLabel] is set,
  /// the button reads [busyLabel] and is off until the future ends.
  final FutureOr<void> Function()? onAction;

  /// What the button reads while [onAction] runs ("Asking it").
  final String? busyLabel;
  final Key? actionKey;

  /// Other fixes, as [OmniListRow]s, in a group under the button.
  final List<Widget> fixes;

  @override
  State<OmniProblem> createState() => _OmniProblemState();
}

class _OmniProblemState extends State<OmniProblem> {
  var _busy = false;

  Future<void> _run() async {
    final run = widget.onAction?.call();
    if (run is! Future || widget.busyLabel == null) return;
    setState(() => _busy = true);
    try {
      await run;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    liveRegion: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        OmniHeroCard(
          title: widget.title,
          subtitle: widget.cause,
          tone: HeroTone.problem,
          trailing: widget.trailing,
          margin: EdgeInsets.zero,
        ),
        const SizedBox(height: OmniGap.item),
        OmniButton(
          key: widget.actionKey,
          label: _busy ? widget.busyLabel! : widget.actionLabel,
          onPressed: widget.onAction == null || _busy ? null : _run,
        ),
        if (widget.fixes.isNotEmpty) ...[
          const SizedBox(height: OmniGap.item),
          OmniListGroup(children: widget.fixes),
        ],
      ],
    ),
  );
}
