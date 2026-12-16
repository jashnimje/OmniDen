import 'package:flutter/material.dart';

import '../design/design.dart';
import '../settings/away_lighting_page.dart' show HomeHelperRows;
import 'suggestions_page.dart' show AutomationHelpers;

/// Home helpers, from Automations' More group: the ready-made automations
/// that need only a switch.
class HomeHelpersPage extends StatelessWidget {
  const HomeHelpersPage({super.key});

  @override
  Widget build(BuildContext context) => ListPage(
    key: const ValueKey('home-helpers-page'),
    title: 'Home helpers',
    children: (context) => [
      Text(
        'Ready-made automations that need only a switch and a few choices.',
        style: OmniText.captionOf(context),
      ),
      const HomeHelperRows(),
    ],
  );
}

/// Ideas for you, from Automations' More group: suggestions from habits,
/// and the templates to start from.
class IdeasPage extends StatelessWidget {
  const IdeasPage({super.key});

  @override
  Widget build(BuildContext context) => ListPage(
    key: const ValueKey('ideas-page'),
    title: 'Ideas for you',
    children: (context) => const [AutomationHelpers()],
  );
}
