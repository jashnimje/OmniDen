import 'package:flutter/material.dart';

import '../headers.dart';
import '../layout.dart';
import '../tokens.dart';
import 'load_state.dart';

/// T1, the root of a tab: the large collapsing title, header [actions],
/// the [house] chip, pinned [filters], then the sectioned scroll body.
/// The body ends clear of the shell's floating button ([fab]) and draws
/// the skeleton, error and [empty] state from [state] itself.
class TabPage extends StatelessWidget {
  const TabPage({
    super.key,
    required this.title,
    required List<Widget> Function(BuildContext context) this.children,
    this.subtitle,
    this.actions = const [],
    this.house,
    this.filters,
    this.heroTitle = false,
    this.fab = true,
    this.state = const OmniLoad.data(),
    this.skeleton = OmniSkeleton.rows,
    this.empty,
    this.banners = const [],
    this.controller,
    this.width,
    this.leading,
    this.titleKey,
  }) : body = null;

  /// A tab whose body is not a plain list (Home's grid). [body] gets the
  /// padding the template would give, FAB clearance included; it shows
  /// only in the data case.
  const TabPage.custom({
    super.key,
    required this.title,
    required Widget Function(BuildContext context, EdgeInsets padding)
    this.body,
    this.subtitle,
    this.actions = const [],
    this.house,
    this.filters,
    this.heroTitle = false,
    this.fab = true,
    this.state = const OmniLoad.data(),
    this.skeleton = OmniSkeleton.rows,
    this.empty,
    this.banners = const [],
    this.controller,
    this.width,
    this.leading,
    this.titleKey,
  }) : children = null;

  final String title;
  final String? subtitle;

  /// Search, help, notifications. Search opens the global Search page.
  final List<Widget> actions;
  final Widget? house;
  final Widget? filters;

  /// The body opens with its own big title.
  final bool heroTitle;

  /// At the start of the actions' row, with the title under it: Home's
  /// house switcher over its greeting.
  final Widget? leading;

  /// The title's key, for tests.
  final Key? titleKey;

  /// The shell draws a floating button on this tab, so the last row
  /// clears it. False for Settings.
  final bool fab;
  final OmniLoad state;
  final OmniSkeleton skeleton;

  /// Shown for [OmniLoadStatus.empty], with the tab's primary action.
  final Widget? empty;

  /// Notices above the data, under the error banner.
  final List<Widget> banners;
  final ScrollController? controller;

  /// How wide the page grows on a wide window. Null caps a list tab at
  /// the reading width and leaves a custom body the whole window; Home
  /// and Make pass [OmniContentWidth.dashboard].
  final OmniContentWidth? width;

  final List<Widget> Function(BuildContext context)? children;
  final Widget Function(BuildContext context, EdgeInsets padding)? body;

  @override
  Widget build(BuildContext context) => OmniTabPage(
    // A list tab caps at the reading width; a custom body lays out its
    // own panes or grid.
    width:
        width ??
        (body == null ? OmniContentWidth.reading : OmniContentWidth.full),
    title: title,
    subtitle: subtitle,
    actions: actions,
    heroTitle: heroTitle,
    leading: leading,
    titleKey: titleKey,
    house: house,
    filters: filters,
    padded: false,
    body: Builder(
      builder: (context) {
        final padding = omniPagePadding(
          context,
          fab ? OmniInsets.fabClearance(context) : OmniInsets.bottom(context),
        );
        if (body != null && state.isData) {
          return omniCustomBody(
            context,
            state: state,
            banners: banners,
            body: (context) => body!(context, padding),
          );
        }
        return ListView(
          controller: controller,
          padding: padding,
          children: omniStateChildren(
            context,
            state: state,
            skeleton: skeleton,
            empty: empty,
            banners: banners,
            fullPageError: true,
            data: (context) => children!(context),
          ),
        );
      },
    ),
  );
}
