import 'dart:async';

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/screen_calls.dart';
import '../../state/providers.dart';
import '../design/design.dart';
import 'terminal_screen.dart';
import 'tool_providers.dart';

/// One port the terminal can open.
typedef SerialPortInfo = ({
  String path,
  String kind,
  String? name,
  String? maker,
});

/// Every serial port: the boards on USB, and the Bluetooth serial boards
/// this phone or computer is paired with. Tapping one opens the terminal.
class SerialPortsPage extends ConsumerStatefulWidget {
  const SerialPortsPage({super.key, this.board});

  /// The board this was opened for, from its page. With one board on USB
  /// the terminal opens on its port straight away.
  final String? board;

  @override
  ConsumerState<SerialPortsPage> createState() => _SerialPortsPageState();
}

class _SerialPortsPageState extends ConsumerState<SerialPortsPage> {
  List<SerialPortInfo>? _ports;
  String? _error;
  var _openedForBoard = false;

  /// Whether the learner asked for the paired Bluetooth boards too. Asking
  /// is what brings up the phone's Nearby devices prompt, so opening the
  /// terminal for a USB board never does.
  var _withBluetooth = false;

  @override
  void initState() {
    super.initState();
    unawaited(_look());
  }

  Future<void> _look() async {
    final container = containerOf(ref);
    setState(() {
      _ports = null;
      _error = null;
    });
    // On a phone, Bluetooth serial boards are listed only once Nearby
    // devices is allowed. The scanner's radio asks for it.
    if (_withBluetooth &&
        container.read(flashRouteProvider) == FlashRoute.phone) {
      await container.read(bleRadioProvider).prepare();
    }
    final r = await container
        .read(engineClientProvider)
        .call(SerialCalls.ports);
    if (!mounted) return;
    setState(() {
      if (r['ok'] != true) {
        _error = 'The ports did not load.';
        _ports = const [];
        return;
      }
      _ports = [
        for (final p in (r['ports'] as List? ?? const []))
          if (p is Map)
            (
              path: '${p['path']}',
              kind: '${p['kind'] ?? 'usb'}',
              name: p['name'] as String?,
              maker: p['maker'] as String?,
            ),
      ];
    });
    final usb = [...?_ports?.where((p) => p.kind != 'bluetooth')];
    if (widget.board != null && !_openedForBoard && usb.length == 1) {
      _openedForBoard = true;
      await _open(usb.single);
    }
  }

  Future<void> _open(SerialPortInfo p) async {
    await Navigator.of(context).push(
      ToolPageRoute<void>(
        builder: (_) => TerminalScreen(
          title: p.name ?? _short(p.path),
          subtitle: p.kind == 'bluetooth' ? 'Bluetooth' : 'USB',
          source: EngineSerialSource(
            ref.read(engineClientProvider),
            p.path,
            bluetooth: p.kind == 'bluetooth',
          ),
        ),
      ),
    );
    if (mounted) await _look();
  }

  static String _short(String path) => path.split('/').last;

  @override
  Widget build(BuildContext context) {
    final ports = _ports;
    final usb = [...?ports?.where((p) => p.kind != 'bluetooth')];
    final bluetooth = [...?ports?.where((p) => p.kind == 'bluetooth')];
    final askBluetooth =
        !_withBluetooth &&
        bluetooth.isEmpty &&
        ref.read(flashRouteProvider) == FlashRoute.phone;
    final showBluetooth = OmniButton.ghost(
      key: const ValueKey('ports-bluetooth'),
      label: 'Show paired Bluetooth boards',
      icon: OmniIcons.bluetooth,
      expand: false,
      onPressed: () {
        setState(() => _withBluetooth = true);
        unawaited(_look());
      },
    );
    return ListPage(
      title: 'Serial terminal',
      actions: [
        OmniIconAction(
          key: const ValueKey('ports-look-again'),
          icon: OmniIcons.retry,
          label: 'Look again',
          onPressed: _look,
        ),
      ],
      state: OmniLoad.flags(
        loading: ports == null,
        error: _error,
        isEmpty: ports != null && ports.isEmpty,
        onRetry: _look,
      ),
      empty: OmniEmptyState(
        key: const ValueKey('ports-none'),
        icon: OmniIcons.board,
        title: 'No board found',
        message: Platform.isIOS
            ? 'iOS has no serial port for apps. Use the Bluetooth '
                  'scanner for boards that talk over BLE.'
            : 'Plug a board in with a USB data cable (some cables only '
                  'charge), and say yes if the phone asks to let Omni Den use '
                  'it. For a Bluetooth serial board, pair it in the phone\'s '
                  'Bluetooth settings first.',
        action: askBluetooth
            ? showBluetooth
            : OmniButton.ghost(
                label: 'Look again',
                icon: OmniIcons.retry,
                onPressed: _look,
              ),
      ),
      children: (context) => [
        Text(
          widget.board == null
              ? 'See what a board prints, and send it lines. A port open here '
                    'is the terminal\'s alone until you leave.'
              : 'Pick the port ${widget.board} is on. A port open here is the '
                    'terminal\'s alone until you leave.',
          style: OmniText.captionOf(context),
        ),
        if (usb.isNotEmpty)
          OmniSection(
            title: 'On USB',
            count: '${usb.length}',
            children: [
              OmniListGroup.collection(
                children: [
                  for (final p in usb)
                    OmniListRow(
                      key: ValueKey('port-${p.path}'),
                      icon: OmniIcons.board,
                      title: p.name ?? _short(p.path),
                      subtitle: [?p.maker, _short(p.path)].join(', '),
                      chevron: true,
                      onTap: () => _open(p),
                    ),
                ],
              ),
              if (askBluetooth)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: showBluetooth,
                )
              else if (bluetooth.isEmpty)
                Text(
                  'A Bluetooth serial board (HC-05, an ESP32 running '
                  'BluetoothSerial) shows here once it is paired in the '
                  'Bluetooth settings.',
                  style: OmniText.captionOf(context),
                ),
            ],
          ),
        if (bluetooth.isNotEmpty)
          OmniSection(
            title: 'Bluetooth',
            count: '${bluetooth.length}',
            children: [
              OmniListGroup.collection(
                children: [
                  for (final p in bluetooth)
                    OmniListRow(
                      key: ValueKey('port-${p.path}'),
                      icon: OmniIcons.bluetooth,
                      title: p.name ?? _short(p.path),
                      subtitle: 'Paired Bluetooth serial board',
                      chevron: true,
                      onTap: () => _open(p),
                    ),
                ],
              ),
            ],
          ),
      ],
    );
  }
}
