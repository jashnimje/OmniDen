import 'package:flutter/material.dart';

import 'tokens.dart';

/// Where an [OmniToolBar] sits on a [ToolPage].
enum OmniToolBarPosition { top, bottom }

/// The chrome of a full-screen tool: one bar of the current mode's
/// actions (undo, redo, more at the top; the run controls at the bottom),
/// on the bar surface, each a 48 dp target, [OmniGap.inline] apart. A
/// bottom bar keeps clear of the gesture bar. It replaces a tool's
/// stacked part, run and navigation bars.
class OmniToolBar extends StatelessWidget {
  const OmniToolBar({
    super.key,
    required this.children,
    this.position = OmniToolBarPosition.bottom,
    this.leading,
  });

  /// The actions, start to end.
  final List<Widget> children;

  /// Pinned at the start (the mode's name or a status).
  final Widget? leading;
  final OmniToolBarPosition position;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final bottom = position == OmniToolBarPosition.bottom;
    return Material(
      color: palette.bar,
      child: SafeArea(
        top: !bottom,
        bottom: bottom,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: OmniTarget.primary),
          child: Padding(
            // A little room above and below, so a 56 dp button in the bar
            // (an empty tool's first action) does not touch its edges.
            padding: OmniInset.pagePadding(context)
                .copyWith(top: OmniSpace.xs, bottom: OmniSpace.xs),
            child: Row(
              children: [
                if (leading != null) Expanded(child: leading!),
                if (leading == null) const Spacer(),
                for (final (i, c) in children.indexed) ...[
                  if (i > 0) const SizedBox(width: OmniGap.inline),
                  c,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
