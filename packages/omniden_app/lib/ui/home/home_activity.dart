import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/history_calls.dart';
import '../../state/clock.dart' show hour12Provider;
import '../../state/providers.dart';
import '../design/design.dart';
import '../devices/device_text.dart' show clock;
import 'logbook_page.dart';
import 'suggestion_card.dart';
import '../fun/your_home_page.dart' show YourHomePage;
import '../shell/shell.dart';

/// The engine events after which today's Activity may read differently: a
/// device changed or stopped answering, an automation finished, or a thing
/// was added, removed or moved.
const _activityEvents = {
  'device.stateChanged',
  'device.offline',
  'device.pollFailed',
  'run.finished',
  deviceChangedEvent,
  'house.thingMoved',
};

/// Today's Activity for Home, from the engine's `home.activity`: the day's
/// device changes (by a person, an automation or the device itself) and
/// automation runs, one line per thing. Read again at most once per
/// [settle] after a change, and kept on screen when a read fails.
class HomeActivityNotifier extends AsyncNotifier<HomeActivityRead> {
  static const settle = Duration(seconds: 1);

  /// How many lines Home shows. The rest are in the logbook.
  static const shown = 5;

  Timer? _reload;

  @override
  Future<HomeActivityRead> build() async {
    final client = ref.watch(engineClientProvider);
    final sub = client.events
        .where((e) => _activityEvents.contains(e['event']))
        .listen(
          (_) => _reload ??= Timer(settle, () {
            _reload = null;
            if (ref.mounted) unawaited(_refresh());
          }),
        );
    ref.onDispose(() {
      unawaited(sub.cancel());
      _reload?.cancel();
      _reload = null;
    });
    return _read();
  }

  Future<HomeActivityRead> _read() async {
    final Json r = await ref
        .read(engineClientProvider)
        .call(
          HistoryCalls.homeActivity,
          HistoryCalls.activityArgs(limit: shown),
        );
    if (r['ok'] != true) throw EngineReadFailed(errorMessage(r));
    return HomeActivityRead.of(r);
  }

  Future<void> _refresh() async {
    try {
      final next = await _read();
      if (ref.mounted) state = AsyncData(next);
    } on EngineReadFailed {
      // The lines already shown stay until a read works.
    }
  }
}

final homeActivityProvider =
    AsyncNotifierProvider<HomeActivityNotifier, HomeActivityRead>(
      HomeActivityNotifier.new,
    );

/// The Activity summary: how much happened today, or "Loading".
String activitySummary(HomeActivityRead? read) => switch (read) {
  null => 'Loading',
  HomeActivityRead(changes: 0) => 'Nothing yet today',
  HomeActivityRead(changes: 1) => '1 thing happened today',
  HomeActivityRead(:final changes, complete: false) =>
    'More than $changes things happened today',
  HomeActivityRead(:final changes) => '$changes things happened today',
};

/// Home's Activity section, collapsed at the end: what changed and ran
/// today, each device or automation once with its newest change, the
/// newest few of them, and See all for the logbook.
class HomeActivitySection extends ConsumerWidget {
  const HomeActivitySection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activity = ref.watch(homeActivityProvider);
    final read = activity.value;
    // An engine that cannot answer (a hub on an older version) says so
    // rather than loading for ever. The logbook stays one tap away.
    final failed = read == null && activity.hasError;
    final lines = read?.lines ?? const <ActivityLine>[];
    final hour12 = ref.watch(hour12Provider);
    final palette = OmniPalette.of(context);
    // Through a flow, so the disclosure keeps no margin of its own.
    return OmniFlow(
      children: [
        OmniDisclosure(
          key: const ValueKey('home-activity'),
          storageId: 'home-activity',
          icon: OmniIcons.history,
          title: 'Activity',
          summary: failed ? 'Did not load' : activitySummary(read),
          children: [
            if (failed)
              Padding(
                key: const ValueKey('home-activity-error'),
                padding: const EdgeInsets.symmetric(vertical: OmniGap.item),
                child: Text(
                  'Today\'s activity did not load. See all opens the logbook.',
                  style: OmniText.captionOf(context),
                ),
              )
            else if (read == null)
              const OmniListSkeleton(rows: 2, label: 'Loading what happened')
            else if (lines.isEmpty)
              Padding(
                key: const ValueKey('home-activity-none'),
                padding: const EdgeInsets.symmetric(vertical: OmniGap.item),
                child: Text(
                  'What runs and changes today shows here.',
                  style: OmniText.captionOf(context),
                ),
              ),
            for (final (i, line) in lines.indexed)
              OmniListRow(
                key: ValueKey('home-activity-$i'),
                icon: logbookIcon(line.entry.kind),
                title: line.entry.title,
                subtitle: line.entry.text,
                value: clock(line.entry.at, hour12: hour12),
                valueColor: line.entry.failed ? palette.bad : palette.muted,
                dot: line.entry.failed ? StatusKind.problem : null,
                semanticLabel:
                    '${line.entry.title}, ${line.entry.text}, '
                    '${clock(line.entry.at, hour12: hour12)}',
              ),
            OmniListRow(
              key: const ValueKey('home-activity-logbook'),
              icon: OmniIcons.history,
              title: 'See all',
              subtitle: 'The logbook: every change, run and arrival',
              chevron: true,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const LogbookPage()),
              ),
            ),
            OmniListRow(
              key: const ValueKey('home-activity-week'),
              icon: OmniIcons.automations,
              title: 'Your week',
              subtitle: 'What ran this week, and your achievements',
              chevron: true,
              divider: false,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const YourHomePage()),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Home's one line about Ideas for you: how many automations the engine
/// suggests from your habits. The ideas themselves live in Automations,
/// where it opens. Nothing shows when there is none.
class HomeIdeasSection extends ConsumerWidget {
  const HomeIdeasSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ideas = ref.watch(suggestionsProvider).value ?? const [];
    if (ideas.isEmpty) return const SizedBox.shrink();
    return OmniListGroup(
      key: const ValueKey('home-ideas'),
      children: [
        OmniListRow(
          key: const ValueKey('home-ideas-open'),
          icon: OmniIcons.autoAwesome,
          title: 'Ideas for you',
          subtitle: ideas.length == 1
              ? '1 automation you could add'
              : '${ideas.length} automations you could add',
          chevron: true,
          divider: false,
          onTap: () => ref
              .read(shellControllerProvider)
              .open(const ScreenLink(AppScreen.ideas)),
        ),
      ],
    );
  }
}
