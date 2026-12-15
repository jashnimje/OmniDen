import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/engine_calls.dart' show ApiFailure, Reply;
import '../../api/tv_calls.dart' show RemoteCalls;
import '../../state/providers.dart';
import '../design/design.dart';
import 'pairing_code_field.dart';

/// Whether the pair sheet can finish pairing [device]. A `secret` pairing
/// ends with the user storing a token, which the guided steps take, so it
/// is not offered as a pairing that cannot complete.
bool pairsInApp(Map device) => switch (device['pairing']) {
  {'method': 'secret'} => false,
  Map() => true,
  _ => false,
};

/// Which pairing the sheet runs.
enum PairRoute {
  /// The one the device's driver needs, with `device.pair`.
  device,

  /// The remote of an Android TV over ADB, with the code the TV shows, as
  /// a second route (`remote.pair`).
  remote,

  /// ADB for an Android TV added by its code, once network debugging is on
  /// (`remote.adb`).
  adb,
}

/// Pairs a device again the way its driver needs (a TV prompt, a Hue link
/// button), or another [route] of an Android TV. The engine says what the
/// user does: the prompt comes from the device's `pairing`, the outcome
/// from the pairing call.
Future<void> showPairDevice(
  BuildContext context,
  Json device, {
  PairRoute route = PairRoute.device,
}) => SheetTemplate.show<void>(
  context,
  builder: (_) => PairDeviceSheet(device: device, route: route),
);

class PairDeviceSheet extends ConsumerStatefulWidget {
  const PairDeviceSheet({
    super.key,
    required this.device,
    this.route = PairRoute.device,
  });

  final Json device;
  final PairRoute route;

  @override
  ConsumerState<PairDeviceSheet> createState() => _PairDeviceSheetState();
}

class _PairDeviceSheetState extends ConsumerState<PairDeviceSheet> {
  var _pairing = false;
  var _paired = false;
  String? _outcome;
  var _failed = false;

  /// The TV shows a code and waits for it to be typed.
  var _needsCode = false;
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  /// Starts pairing, or with [code] finishes it. A wrong code keeps the
  /// box up so it can be typed again.
  Future<void> _pair({String? code}) async {
    final devices = ref.read(devicesProvider.notifier);
    setState(() {
      _pairing = true;
      _outcome = null;
    });
    final reply = await _call(code);
    if (reply.ok) await devices.refresh();
    if (!mounted) return;
    setState(() {
      _pairing = false;
      _paired = reply.value?.paired == true;
      _failed = !reply.ok;
      if (reply.value?.needsCode == true) {
        _needsCode = true;
        _code.clear();
      } else if (_paired) {
        _needsCode = false;
      }
      _outcome =
          reply.value?.message ??
          switch (reply.failure) {
            final f? => pairFailureText(f),
            null => null,
          };
    });
  }

  void _sendCode() => _pair(code: _code.text.trim().toUpperCase());

  Future<Reply<({bool paired, bool needsCode, String? message})>> _call(
    String? code,
  ) async {
    final id = '${widget.device['id']}';
    if (widget.route == PairRoute.device) {
      return ref.read(engineApiProvider).pairDevice(id, code: code);
    }
    final Json result;
    try {
      result = await ref
          .read(engineClientProvider)
          .call(
            widget.route == PairRoute.remote
                ? RemoteCalls.pair
                : RemoteCalls.adb,
            widget.route == PairRoute.remote
                ? RemoteCalls.pairArgs(id, code: code)
                : {'id': id},
          );
    } on Object {
      return const Reply.failed(ApiFailure.unreachable);
    }
    if (result['ok'] != true) return Reply.failed(ApiFailure.of(result));
    return Reply.ok((
      paired: result['paired'] == true,
      needsCode: result['needsCode'] == true,
      message: result['message'] as String?,
    ));
  }

  /// What the user does first, before the pairing call says more.
  String get _prompt => switch (widget.route) {
    PairRoute.device =>
      '${(widget.device['pairing'] as Map?)?['prompt'] ?? ''}',
    PairRoute.remote =>
      'Keep the TV on. Tap Start pairing, then type the code the TV shows.',
    PairRoute.adb =>
      'On the TV open Developer options and turn on network debugging (it '
          'can be called ADB debugging). Then tap Start pairing. When the '
          'TV asks "Allow USB debugging?", tick "Always allow from this '
          'computer" and choose Allow.',
  };

  @override
  Widget build(BuildContext context) {
    return SheetTemplate(
      title: switch (widget.route) {
        PairRoute.device => 'Pair ${widget.device['name']}',
        PairRoute.remote => 'Pair the remote of ${widget.device['name']}',
        PairRoute.adb => 'Network debugging on ${widget.device['name']}',
      },
      primaryLabel: _paired
          ? 'Done'
          : _needsCode
          ? 'Pair'
          : _outcome == null
          ? 'Start pairing'
          : 'Try again',
      primaryKey: ValueKey(
        _paired
            ? 'pair-done'
            : _needsCode
            ? 'pair-send-code'
            : 'pair-start',
      ),
      onPrimary: _paired
          ? () => Navigator.of(context).pop()
          : _pairing
          ? null
          : _needsCode
          ? (isPairingCode(_code.text) ? _sendCode : null)
          : _pair,
      children: (context) => [
        Text(_prompt, key: const ValueKey('pair-prompt'), style: OmniText.body),
        if (_needsCode && !_paired) ...[
          const SizedBox(height: OmniSpace.md),
          PairingCodeField(
            controller: _code,
            tvName: '${widget.device['name'] ?? 'the TV'}',
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) {
              if (!_pairing && isPairingCode(_code.text)) _sendCode();
            },
          ),
          OmniButton.ghost(
            key: const ValueKey('pair-new-code'),
            label: 'Show a new code',
            onPressed: _pairing ? null : _pair,
          ),
        ],
        if (_pairing)
          const Padding(
            padding: EdgeInsets.only(top: OmniSpace.md),
            child: OmniProgressBar(semanticLabel: 'Pairing'),
          ),
        if (_outcome case final outcome?)
          Padding(
            padding: const EdgeInsets.only(top: OmniSpace.md),
            child: _failed
                ? OmniBanner.error(outcome, key: const ValueKey('pair-outcome'))
                : OmniBanner.info(outcome, key: const ValueKey('pair-outcome')),
          ),
      ],
    );
  }
}

/// What a failed pairing says. A TV that refused the key answers needs_user
/// with CLI wording ("omni device pair"), so the app says it in plain words.
String pairFailureText(ApiFailure f) => f.type == 'needs_user'
    ? 'The TV did not let Omni Den in. Look at the TV, choose Allow and tick '
          'Always allow, then try again.'
    : f.message;
