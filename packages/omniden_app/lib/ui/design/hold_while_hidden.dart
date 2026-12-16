import 'package:flutter/widgets.dart';

/// Keeps showing [child] as it was last built while its page is hidden
/// under another page (or is a hidden tab), and takes the new one the
/// frame after the page shows again.
///
/// A page that lays out again while it is hidden, or in the very frame it
/// comes back, can crash the semantics tree in Flutter 3.47 whenever a
/// screen reader is on. The hidden page keeps the semantics state it had
/// when it was last shown. The relayout clears its list's geometry, and
/// with that stale state nothing recomputes it, so the next semantics
/// flush throws a null check on `geometry!` in
/// `_RenderObjectSemantics._buildSemanticsSubtree` (flutter/flutter#197208,
/// closed without a fix). Holding the page still while it is hidden, and
/// for its first frame back, lets the framework rebuild that state before
/// anything moves. `OmniPage` and `OmniTabPage` build inside this, so
/// every page template holds while hidden. Widgets inside still rebuild
/// on their own state and streams; only what the page passes down waits.
class OmniHoldWhileHidden extends StatefulWidget {
  const OmniHoldWhileHidden({super.key, required this.child});

  final Widget child;

  @override
  State<OmniHoldWhileHidden> createState() => _OmniHoldWhileHiddenState();
}

class _OmniHoldWhileHiddenState extends State<OmniHoldWhileHidden> {
  Widget? _shown;
  var _hidden = false;

  @override
  Widget build(BuildContext context) {
    // A page under another one, or a tab not on screen, has its tickers
    // off. Reading it here rebuilds this as the page shows again.
    final shows = TickerMode.valuesOf(context).enabled;
    if (_shown == null || (shows && !_hidden)) {
      _shown = widget.child;
    } else if (!shows) {
      _hidden = true;
    } else {
      // Back on screen: as it was for this frame, the new one in the next.
      _hidden = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }
    return _shown!;
  }
}
