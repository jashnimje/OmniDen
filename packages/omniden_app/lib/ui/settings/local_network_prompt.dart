import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/providers.dart' show containerOf;
import '../design/design.dart';
import 'phone_access.dart';

/// Whether this phone asks for local network access and Omni Den does not
/// have it: Android 17 and later before the grant. Null while not known.
final localNetworkMissingProvider = Provider<bool?>((ref) {
  final access = ref.watch(phoneAccessStateProvider).value;
  if (access == null) return null;
  return access.localNetworkNeeded && access.localNetwork == false;
});

/// Whether a screen shows [LocalNetworkPrompt]: the engine said a look was
/// refused ([refused]), or the phone says access is missing.
bool wantsLocalNetworkPrompt(WidgetRef ref, {bool refused = false}) =>
    refused || ref.watch(localNetworkMissingProvider) == true;

/// The one prompt a screen shows while Omni Den may not use the local
/// network, with a button that asks for it. A screen shows it when
/// [wantsLocalNetworkPrompt] says so: the engine's refusal covers iOS, where
/// the app cannot read the permission. [onGranted] runs once access is
/// there, so the screen looks again.
///
/// The first tap asks the system where the phone can ask (Android 17 and
/// later). Once the person has said no, and on a phone that cannot ask
/// (iOS asks by itself the first time the app looks), only the system
/// settings change it, so the button opens them.
class LocalNetworkPrompt extends ConsumerStatefulWidget {
  const LocalNetworkPrompt({super.key, this.onGranted});

  final VoidCallback? onGranted;

  static const text =
      'Omni Den needs local network access to find and control the lights, '
      'plugs, TVs and boards on your Wi-Fi.';

  @override
  ConsumerState<LocalNetworkPrompt> createState() => _LocalNetworkPromptState();
}

class _LocalNetworkPromptState extends ConsumerState<LocalNetworkPrompt> {
  late final AppLifecycleListener _lifecycle;
  var _askedOnce = false;
  var _granted = false;

  @override
  void initState() {
    super.initState();
    // A grant made in the system settings shows when the person comes back.
    _lifecycle = AppLifecycleListener(
      onResume: () => ref.invalidate(phoneAccessStateProvider),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// Whether a tap goes to the system settings rather than asking.
  bool _toSettings(PhoneAccessState? access) =>
      _askedOnce || access?.localNetworkNeeded == false;

  Future<void> _allow() async {
    final container = containerOf(ref);
    final access = container.read(phoneAccessProvider);
    if (_toSettings(container.read(phoneAccessStateProvider).value)) {
      await access.openAppSettings();
      return;
    }
    final ok = await access.askLocalNetwork();
    container.invalidate(phoneAccessStateProvider);
    if (!mounted) return;
    if (ok) {
      _grant();
    } else {
      setState(() => _askedOnce = true);
    }
  }

  void _grant() {
    if (_granted) return;
    setState(() => _granted = true);
    widget.onGranted?.call();
  }

  @override
  Widget build(BuildContext context) {
    // Granted in the system settings while this screen was open.
    ref.listen(localNetworkMissingProvider, (was, now) {
      if (was == true && now == false) _grant();
    });
    if (_granted) return const SizedBox.shrink();
    final toSettings = _toSettings(ref.watch(phoneAccessStateProvider).value);
    return OmniBanner.warning(
      key: const ValueKey('local-network-prompt'),
      toSettings
          ? '${LocalNetworkPrompt.text} Allow it in the system settings.'
          : LocalNetworkPrompt.text,
      actionLabel: toSettings ? 'Open settings' : 'Allow local network access',
      onAction: _allow,
    );
  }
}
