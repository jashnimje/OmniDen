import 'package:flutter/material.dart';

import '../headers.dart';
import '../layout.dart' show OmniContentWidth;
import '../tool_bar.dart';

/// T9, a full-screen tool (the workbench, the simulator, the terminal,
/// the run diagram, the TV mirror): a small title with the tool's
/// [actions], the [canvas] edge to edge over the whole window, and one
/// [toolBar] at the bottom. The page ignores the reading width. The shell
/// hides its navigation bar while a tool page shows (Decision 5), so back
/// is the way out: the page tells the [OmniToolHost] above its navigator
/// which route it is on.
///
/// Open one with [ToolPage.open] (or push a [ToolPageRoute]), never a plain
/// page route: in the detail pane of [OmniTwoPanes] a plain route would put
/// the tool in the narrow pane beside the list, under the rail.
class ToolPage extends StatefulWidget {
  const ToolPage({
    super.key,
    required this.title,
    required this.canvas,
    this.actions = const [],
    this.toolBar,
  });

  final String title;
  final List<Widget> actions;

  /// The tool itself, which pads itself.
  final WidgetBuilder canvas;

  /// Usually an [OmniToolBar].
  final Widget? toolBar;

  /// Opens the tool [builder] makes over the whole window, from anywhere,
  /// a pane of [OmniTwoPanes] included.
  static Future<T?> open<T extends Object?>(
    BuildContext context,
    WidgetBuilder builder, {
    RouteSettings? settings,
  }) =>
      Navigator.of(context)
          .push(ToolPageRoute<T>(builder: builder, settings: settings));

  @override
  State<ToolPage> createState() => _ToolPageState();
}

/// The route a [ToolPage] opens on. A pane of [OmniTwoPanes] hands it to
/// the navigator round the panes, so the tool has the whole window, and
/// the shell hides its navigation from the first frame.
class ToolPageRoute<T> extends MaterialPageRoute<T> {
  ToolPageRoute({required super.builder, super.settings});
}

/// Marks the navigators inside the panes of [OmniTwoPanes], so a
/// [ToolPage] can tell it was opened in one on a plain route.
class OmniPaneScope extends InheritedWidget {
  const OmniPaneScope({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<OmniPaneScope>() != null;

  @override
  bool updateShouldNotify(OmniPaneScope oldWidget) => false;
}

class _ToolPageState extends State<ToolPage> {
  OmniToolHost? _host;
  Route<Object?>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final host = OmniToolHost.maybeOf(context);
    final route = ModalRoute.of(context);
    assert(
      !OmniPaneScope.of(context) || route is ToolPageRoute,
      'A ToolPage opened inside a pane of OmniTwoPanes. Open it with '
      'ToolPage.open, so it covers the whole window.',
    );
    if (identical(host, _host) && identical(route, _route)) return;
    _leave();
    _host = host;
    _route = route;
    if (route != null) host?.onTool(route, true);
  }

  void _leave() {
    if (_route case final route?) _host?.onTool(route, false);
  }

  @override
  void dispose() {
    _leave();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OmniPage(
    title: widget.title,
    actions: widget.actions,
    large: false,
    padded: false,
    width: OmniContentWidth.full,
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: Builder(builder: widget.canvas)),
        ?widget.toolBar,
      ],
    ),
  );
}

/// Placed above a navigator by the shell: a [ToolPage] on one of its
/// routes reports the route with [onTool] (true as it arrives, false as
/// it goes), so the shell can hide its navigation while that route is in
/// front.
class OmniToolHost extends InheritedWidget {
  const OmniToolHost({super.key, required this.onTool, required super.child});

  final void Function(Route<Object?> route, bool shown) onTool;

  static OmniToolHost? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<OmniToolHost>();

  @override
  bool updateShouldNotify(OmniToolHost oldWidget) => false;
}
