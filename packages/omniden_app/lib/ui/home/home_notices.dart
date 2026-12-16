import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/engine_calls.dart';
import '../../service/permissions.dart';
import '../../state/notices.dart';
import '../add/add_page.dart' show openAddThing;
import '../add/guided_steps_page.dart' show addAndFollow;
import '../design/design.dart';
import '../settings/places_page.dart' show PlacesPage, zonesProvider;
import 'home_extras.dart' show foundNearbyProvider, homeViewProvider;
import 'home_presence.dart';

/// The Android switches the service reads in `Permissions.status`, and
/// the system pages that turn them on.
abstract interface class PhoneSwitches {
  /// `{locationOn, exactAlarms, ...}`, or null off Android.
  Future<Map<String, Object?>?> status();
  Future<void> openLocationSwitch();
  Future<void> openExactAlarms();
}

class AndroidPhoneSwitches implements PhoneSwitches {
  const AndroidPhoneSwitches([this.permissions = const Permissions()]);

  final Permissions permissions;

  @override
  Future<Map<String, Object?>?> status() => permissions.status();

  @override
  Future<void> openLocationSwitch() => permissions.openLocationSwitch();

  @override
  Future<void> openExactAlarms() => permissions.askForExactAlarms();
}

final phoneSwitchesProvider = Provider<PhoneSwitches>(
  (ref) => const AndroidPhoneSwitches(),
);

/// What the phone's switches are now. Read again each time the app comes
/// back, so a switch turned on in Android's settings clears its notice.
final phoneSwitchStatusProvider = FutureProvider<Map<String, Object?>?>((
  ref,
) async {
  try {
    return await ref.watch(phoneSwitchesProvider).status();
  } on Object {
    return null;
  }
});

/// One thing on Home that stops part of Omni Den from working, or that it
/// cannot do yet, with the button that fixes it.
class HomeNotice {
  const HomeNotice({
    required this.id,
    required this.message,
    required this.action,
    required this.onAction,
    this.warning = true,
    this.short,
    this.putsAway = false,
    this.icon,
  });

  /// Whether [action] itself puts the notice away (Got it), so it needs
  /// no Not now beside it.
  final bool putsAway;

  /// The icon beside an info notice, the place pin when null.
  final IconData? icon;

  /// Whether Not now can put it away: a notice that does not block use. A
  /// warning says something has stopped working, so it stays until fixed.
  bool get canPutAway => !warning;

  final String id;
  final String message;

  /// The message in a line, for large text, where [message] would take a
  /// third of the screen. Null when [message] is already short.
  final String? short;
  final String action;
  final VoidCallback onAction;
  final bool warning;
}

/// The notices for [presence], the phone's [status] switches and whether
/// any place uses Wi-Fi ([wifiPlace]).
List<HomeNotice> homeNotices({
  required PresenceShown? presence,
  required Map<String, Object?>? status,
  required bool wifiPlace,
  required VoidCallback setUpPresence,
  required VoidCallback turnOnLocation,
  required VoidCallback allowAlarms,
  bool firstHome = false,
  List<Json> found = const [],
  void Function(Json found)? addFound,
}) => [
  if (presence == PresenceShown.notSetUp)
    HomeNotice(
      id: 'presence',
      message:
          '$presenceNotSetUp. Omni Den cannot tell yet whether you are home, '
          'so it does not say you are away.',
      action: 'Set up presence',
      onAction: setUpPresence,
      warning: false,
      short: 'Omni Den cannot tell yet whether you are home.',
    ),
  if (wifiPlace && status?['locationOn'] == false)
    HomeNotice(
      id: 'location-off',
      message: 'Location is off, so arriving by Wi-Fi cannot be seen.',
      action: 'Turn on location',
      onAction: turnOnLocation,
    ),
  if (status?['exactAlarms'] == false)
    HomeNotice(
      id: 'alarms-off',
      message:
          'Alarms and reminders is off, so timed automations may run late.',
      action: 'Allow it',
      onAction: allowAlarms,
    ),
  // The first Home with a device says once how a tile works.
  if (firstHome)
    HomeNotice(
      id: tilesGuideNotice,
      message:
          "Tap a tile's icon to switch it, tap the tile to open it, and hold "
          'it for quick controls.',
      short: 'Tap the icon to switch, the tile to open, hold for more.',
      action: 'Got it',
      onAction: () {},
      warning: false,
      putsAway: true,
      icon: OmniIcons.info,
    ),
  // A device that joined the Wi-Fi after setup, once. After Not now it
  // stays listed on Add.
  for (final f in found)
    HomeNotice(
      id: 'found-${f['key']}',
      message: '${f['words']}',
      action: 'Add',
      onAction: () => addFound?.call(f),
      warning: false,
      icon: OmniIcons.add,
    ),
];

/// The id of the card that says how a tile works.
const tilesGuideNotice = 'tiles-guide';

/// Home's notice: presence that nothing detects, or an Android switch
/// that stops arrivals or timed automations from working. At most one
/// shows, in that order.
class HomeNotices extends ConsumerStatefulWidget {
  const HomeNotices({super.key, required this.devices});

  /// From this text size a notice uses its short words.
  static const compactFrom = 1.3;

  final List<DeviceView> devices;

  @override
  ConsumerState<HomeNotices> createState() => _HomeNoticesState();
}

class _HomeNoticesState extends ConsumerState<HomeNotices> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        ref.invalidate(phoneSwitchStatusProvider);
        // Back in the app: look on the Wi-Fi again for anything new, and
        // mention one thing found since setup (gap 15).
        unawaited(_lookAgain());
      },
    );
  }

  Future<void> _lookAgain() async {
    if (widget.devices.isEmpty) return;
    await ref.read(homeViewProvider).found(scan: true);
    if (mounted) ref.invalidate(foundNearbyProvider);
  }

  Future<void> _addFound(Json found) async {
    final candidate = found['candidate'];
    if (candidate is! Map) {
      await openAddThing(context);
      return;
    }
    await addAndFollow(
      context,
      ref,
      Map<String, Object?>.from(candidate),
      name: '${found['name'] ?? candidate['name'] ?? 'Device'}',
      always: true,
    );
    if (mounted) ref.invalidate(foundNearbyProvider);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final zones = ref.watch(zonesProvider).value ?? const <Json>[];
    final switches = ref.read(phoneSwitchesProvider);
    final notices = homeNotices(
      presence: watchPresence(ref, widget.devices),
      status: ref.watch(phoneSwitchStatusProvider).value,
      wifiPlace: zones.any((z) => z['wifi'] is Map && zoneDetects(z)),
      setUpPresence: () => Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const PlacesPage())),
      turnOnLocation: switches.openLocationSwitch,
      allowAlarms: switches.openExactAlarms,
      firstHome: widget.devices.any((d) => d.favourite),
      // Looked for once a session, only once Home has its own devices.
      found: widget.devices.isEmpty
          ? const []
          : ref.watch(foundNearbyProvider).value ?? const [],
      // Add adds that one device, as Add's own found list does, and then
      // follows the steps it needs.
      addFound: (f) => _addFound(f),
    );
    final putAway = ref.watch(putAwayNoticesProvider).value ?? const {};
    final shown = [
      for (final n in notices)
        if (!n.canPutAway || !putAway.contains(n.id)) n,
    ];
    if (shown.isEmpty) return const SizedBox.shrink();
    void notNow(HomeNotice n) =>
        ref.read(putAwayNoticesProvider.notifier).putAway(n.id);
    // One notice at a time, the one that matters most, so Home stays calm.
    // The next shows once it is fixed or put away. At large text it says
    // it in a line.
    final large =
        MediaQuery.textScalerOf(context).scale(16) / 16 >=
        HomeNotices.compactFrom;
    String words(HomeNotice n) => large ? n.short ?? n.message : n.message;
    // Through a flow, so the banner is placed and keeps no margin of its
    // own: Home puts the gap.
    return OmniFlow(
      children: [
        for (final n in shown.take(1))
          n.warning
              ? OmniBanner.warning(
                  words(n),
                  key: ValueKey('home-notice-${n.id}'),
                  actionLabel: n.action,
                  onAction: n.onAction,
                )
              : OmniBanner.info(
                  words(n),
                  key: ValueKey('home-notice-${n.id}'),
                  actionLabel: n.action,
                  onAction: n.putsAway
                      ? () {
                          n.onAction();
                          notNow(n);
                        }
                      : n.onAction,
                  secondaryLabel: n.canPutAway && !n.putsAway
                      ? 'Not now'
                      : null,
                  secondaryKey: ValueKey('home-notice-not-now-${n.id}'),
                  onSecondary: n.canPutAway && !n.putsAway
                      ? () => notNow(n)
                      : null,
                  showIcon: true,
                  icon: n.icon ?? OmniIcons.place,
                ),
      ],
    );
  }
}
