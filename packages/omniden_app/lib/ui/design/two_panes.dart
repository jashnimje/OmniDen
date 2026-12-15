import 'package:flutter/material.dart';

import 'templates/tool_page.dart' show OmniPaneScope, ToolPageRoute;
import 'tokens.dart';

/// A list beside its detail, for a tab root on an expanded or large
/// window ([OmniWidth.twoPanes]): the [list] pane [OmniWidth.listPaneWidth]
/// wide, then the detail pane up to the reading width, the two centred on
/// the window with the page margin outside them.
///
/// A page the list opens with `Navigator.push` shows in the detail pane,
/// over the [placeholder], so rows that push their own page need no
/// change. A sheet, dialog or menu still opens over the whole window, and
/// so does a full-screen tool ([ToolPageRoute]) pushed from either pane,
/// with the shell's navigation hidden.
/// [detail], when given, is the detail pane's first page in place of the
/// [placeholder] (Devices shows the chosen device), and [detailKey]
/// starts its stack again when the choice changes.
class OmniTwoPanes extends StatefulWidget {
  const OmniTwoPanes({
    super.key,
    required this.list,
    required this.placeholder,
    this.detail,
    this.detailKey,
    this.detailName,
  });

  final Widget list;
  final Widget placeholder;
  final Widget? detail;
  final Key? detailKey;

  /// The route name of [detail], for what reads the current location.
  final String? detailName;

  @override
  State<OmniTwoPanes> createState() => _OmniTwoPanesState();
}

class _OmniTwoPanesState extends State<OmniTwoPanes> {
  var _detail = GlobalKey<NavigatorState>();
  late final _list = ValueNotifier<Widget>(widget.list);

  @override
  void didUpdateWidget(OmniTwoPanes old) {
    super.didUpdateWidget(old);
    _list.value = widget.list;
    // A new choice starts the detail pane's stack again.
    if (old.detailKey != widget.detailKey) _detail = GlobalKey();
  }

  @override
  void dispose() {
    _list.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = OmniWidth.of(context);
    final palette = OmniPalette.of(context);
    final radius = BorderRadius.circular(OmniRadii.card);
    final first = widget.detail ?? widget.placeholder;
    return Padding(
      padding: OmniInset.pagePadding(context),
      child: Align(
        // Lined up with the page title above it, not centred under it.
        alignment: AlignmentDirectional.topStart,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: w.listPaneWidth + w.gutter + w.readingWidth,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: w.listPaneWidth,
                child: OmniPaneScope(
                  child: _PaneNavigator(
                    detail: () => _detail.currentState,
                    onGenerateRoute: (settings) => PageRouteBuilder<void>(
                      settings: settings,
                      pageBuilder: (_, _, _) => ValueListenableBuilder<Widget>(
                        valueListenable: _list,
                        builder: (_, list, _) => list,
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(width: w.gutter),
              Expanded(
                child: Padding(
                  // Level with the list's first block, under the title.
                  padding: const EdgeInsets.symmetric(
                    vertical: OmniGap.pageTop,
                  ),
                  child: ClipRRect(
                    borderRadius: radius,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: palette.background,
                        border: Border.all(color: palette.outlineVariant),
                        borderRadius: radius,
                      ),
                      child: OmniPaneScope(
                        child: _PaneNavigator(
                          key: _detail,
                          onGenerateRoute: (settings) =>
                              MaterialPageRoute<void>(
                                settings: widget.detailName == null
                                    ? settings
                                    : RouteSettings(name: widget.detailName),
                                builder: (_) => first,
                              ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One pane's navigator. A full-screen tool goes to the navigator round
/// the panes. In the list pane ([detail] given) a page replaces what the
/// detail pane showed, and a sheet, dialog or menu opens over the window.
class _PaneNavigator extends Navigator {
  const _PaneNavigator({
    super.key,
    this.detail,
    required RouteFactory super.onGenerateRoute,
  });

  /// The detail pane's navigator, once it is built; null for the detail
  /// pane itself.
  final NavigatorState? Function()? detail;

  @override
  NavigatorState createState() => _PaneNavigatorState();
}

class _PaneNavigatorState extends NavigatorState {
  // Navigator.of would find this navigator itself.
  NavigatorState get _outer =>
      context.findAncestorStateOfType<NavigatorState>()!;

  @override
  Future<T?> push<T extends Object?>(Route<T> route) {
    if (route is ToolPageRoute) return _outer.push(route);
    final detail = (widget as _PaneNavigator).detail;
    if (detail == null) return super.push(route);
    final pane = detail();
    if (route is PageRoute && pane != null) {
      return pane.pushAndRemoveUntil(route, (r) => r.isFirst);
    }
    return _outer.push(route);
  }
}
