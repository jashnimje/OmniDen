/// The simulated network beside a running board with a radio: where the
/// board is on the Wi-Fi, a browser that opens the board's own pages, the
/// MQTT broker's messages with a line to publish, and a phone that
/// connects to the board over Bluetooth LE.
library;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:omniden_sim/omniden_sim.dart' show pageLinks, pageText;

import '../design/design.dart';
import 'sim_controller.dart';

class SimNetworkPanel extends StatelessWidget {
  const SimNetworkPanel({super.key, required this.controller});

  final SimController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller.drawing,
    builder: (context, _) {
      final n = controller.network;
      if (n == null) {
        return Text(
          'Run the program to see the board on the network.',
          key: const ValueKey('sim-network-waiting'),
          style: OmniText.captionOf(context),
        );
      }
      return Column(
        key: const ValueKey('sim-network'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _WifiStatus(network: n),
          // The browser only reaches the board's own pages, so it shows
          // once the board serves some.
          if ((n['listening'] as List? ?? const []).isNotEmpty ||
              (n['pages'] as List? ?? const []).isNotEmpty) ...[
            const OmniSectionHeader('Browser'),
            _Browser(controller: controller, network: n),
          ],
          if (n['broker'] case final Map broker) ...[
            const OmniSectionHeader('MQTT'),
            _Mqtt(controller: controller, broker: broker.cast()),
          ],
          if (n['ble'] case final Map ble when ble['name'] != null) ...[
            const OmniSectionHeader('Phone over Bluetooth'),
            _Ble(controller: controller, ble: ble.cast()),
          ],
        ],
      );
    },
  );
}

/// The board's place on the network, in one line.
String networkStatus(Map<String, Object?> n) {
  final joined = n['joined'] == true;
  final ap = n['access_point'] as String?;
  final mdns = n['mdns'] as String?;
  final where = [
    if (joined) 'On ${n['wifi']} at ${n['ip']}',
    if (ap != null) 'Its own network $ap at 192.168.4.1',
    if (mdns != null) 'named $mdns.local',
  ];
  if (where.isEmpty) {
    final networks = (n['networks'] as List? ?? const []).cast<String>();
    return networks.isEmpty
        ? 'Not on Wi-Fi. This circuit has no Wi-Fi network for it to join.'
        : 'Not on Wi-Fi yet. It can join ${networks.join(', ')}.';
  }
  return '${where.join(', ')}.';
}

class _WifiStatus extends StatelessWidget {
  const _WifiStatus({required this.network});

  final Map<String, Object?> network;

  @override
  Widget build(BuildContext context) {
    final listening = (network['listening'] as List? ?? const []).cast<int>();
    return OmniListGroup(
      children: [
        OmniListRow(
          key: const ValueKey('sim-network-wifi'),
          icon: network['joined'] == true || network['access_point'] != null
              ? Symbols.wifi_rounded
              : Symbols.wifi_off_rounded,
          title: 'Wi-Fi',
          subtitle: [
            networkStatus(network),
            if (listening.isNotEmpty)
              'Serving pages on port ${listening.join(', ')}.',
          ].join(' '),
          subtitleLines: 4,
          divider: false,
        ),
      ],
    );
  }
}

class _Browser extends StatefulWidget {
  const _Browser({required this.controller, required this.network});

  final SimController controller;
  final Map<String, Object?> network;

  @override
  State<_Browser> createState() => _BrowserState();
}

class _BrowserState extends State<_Browser> {
  late final _address = TextEditingController(text: _home);

  String get _home {
    final n = widget.network;
    if (n['joined'] == true) return 'http://${n['ip']}/';
    if (n['access_point'] != null) return 'http://192.168.4.1/';
    if (n['mdns'] case final String m) return 'http://$m.local/';
    return '/';
  }

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  void _open(String url) {
    final full = url.startsWith('/') && _home.startsWith('http')
        ? '${_home.substring(0, _home.length - 1)}$url'
        : url;
    _address.text = full;
    widget.controller.fetch(full);
  }

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final pages = [
      for (final p in widget.network['pages'] as List? ?? const [])
        (p as Map).cast<String, Object?>(),
    ];
    final page = pages.lastOrNull;
    final status = page?['status'] as int?;
    final body = '${page?['body'] ?? ''}';
    final html = '${page?['content_type'] ?? ''}'.contains('html');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OmniTextField(
          label: 'Address',
          fieldKey: const ValueKey('sim-browser-address'),
          controller: _address,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.go,
          onSubmitted: _open,
          action: OmniIconAction(
            key: const ValueKey('sim-browser-go'),
            icon: Symbols.arrow_forward_rounded,
            label: 'Open',
            color: palette.accent,
            onPressed: () => _open(_address.text.trim()),
          ),
        ),
        if (page != null) ...[
          const SizedBox(height: OmniGap.inline),
          Container(
            key: const ValueKey('sim-browser-page'),
            decoration: OmniDepth.surface(
              color: palette.raised,
              radius: BorderRadius.circular(OmniRadii.field),
            ),
            padding: OmniInset.card,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  switch (status) {
                    null => 'Waiting for the board to answer...',
                    -1 => '${page['error'] ?? 'The board did not answer.'}',
                    _ => '$status from ${page['url']}',
                  },
                  key: const ValueKey('sim-browser-status'),
                  style: OmniText.captionOf(context),
                ),
                if (status != null && status > 0) ...[
                  const SizedBox(height: OmniGap.inline),
                  SelectableText(
                    html ? pageText(body) : body,
                    key: const ValueKey('sim-browser-text'),
                    style: html ? OmniText.body : OmniText.monoMedium,
                  ),
                  if (html)
                    OmniChipRow.wraps(
                      children: [
                        for (final (i, (words, href)) in pageLinks(
                          body,
                        ).indexed)
                          OmniFilterChip(
                            key: ValueKey('sim-browser-link-$i'),
                            label: words.isEmpty ? href : words,
                            selected: false,
                            onTap: () => _open(href),
                          ),
                      ],
                    ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Mqtt extends StatefulWidget {
  const _Mqtt({required this.controller, required this.broker});

  final SimController controller;
  final Map<String, Object?> broker;

  @override
  State<_Mqtt> createState() => _MqttState();
}

class _MqttState extends State<_Mqtt> {
  final _topic = TextEditingController();

  @override
  void initState() {
    super.initState();
    final filters = (widget.broker['filters'] as List? ?? const [])
        .cast<String>();
    _topic.text =
        filters
            .where((f) => !f.contains('#') && !f.contains('+'))
            .firstOrNull ??
        '';
  }

  @override
  void dispose() {
    _topic.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.broker;
    final palette = OmniPalette.of(context);
    final messages = [
      for (final m in b['messages'] as List? ?? const [])
        (m as Map).cast<String, Object?>(),
    ];
    final filters = (b['filters'] as List? ?? const []).cast<String>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          [
            b['board'] == null
                ? 'The board is not on the broker at ${b['host']} yet.'
                : 'The board is on the broker at ${b['host']}.',
            if (filters.isNotEmpty) 'It listens to ${filters.join(', ')}.',
          ].join(' '),
          key: const ValueKey('sim-mqtt-status'),
          style: OmniText.captionOf(context),
        ),
        const SizedBox(height: OmniGap.inline),
        Container(
          key: const ValueKey('sim-mqtt-messages'),
          constraints: const BoxConstraints(maxHeight: 200),
          decoration: OmniDepth.surface(
            color: palette.raised,
            radius: BorderRadius.circular(OmniRadii.field),
          ),
          padding: OmniInset.card,
          child: messages.isEmpty
              ? Text('No messages yet.', style: OmniText.captionOf(context))
              : ListView(
                  shrinkWrap: true,
                  reverse: true,
                  children: [
                    for (final m in messages.reversed)
                      Text(
                        '${m['from'] == 'board' ? 'Board' : 'You'}: '
                        '${m['topic']}  ${m['payload']}',
                        style: OmniText.monoMedium.copyWith(
                          color: m['from'] == 'board'
                              ? palette.text
                              : palette.accent,
                        ),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: OmniGap.item),
        OmniTextField(
          label: 'Topic',
          fieldKey: const ValueKey('sim-mqtt-topic'),
          controller: _topic,
          style: OmniText.monoMedium,
        ),
        const SizedBox(height: OmniGap.inline),
        OmniSendField(
          label: 'Message to publish',
          fieldKey: const ValueKey('sim-mqtt-payload'),
          sendKey: const ValueKey('sim-mqtt-send'),
          onSend: (text) async {
            final topic = _topic.text.trim();
            if (topic.isEmpty) return false;
            widget.controller.publish(topic, text);
            return true;
          },
        ),
      ],
    );
  }
}

class _Ble extends StatelessWidget {
  const _Ble({required this.controller, required this.ble});

  final SimController controller;
  final Map<String, Object?> ble;

  @override
  Widget build(BuildContext context) {
    final connected = ble['connected'] == true;
    final values = (ble['characteristics'] as Map? ?? const {})
        .cast<String, Object?>();
    final props = (ble['props'] as Map? ?? const {}).cast<String, Object?>();
    final notes = [
      for (final n in ble['notifications'] as List? ?? const [])
        (n as Map).cast<String, Object?>(),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OmniListGroup(
          children: [
            OmniListRow(
              key: const ValueKey('sim-ble-board'),
              icon: connected
                  ? Symbols.bluetooth_connected_rounded
                  : Symbols.bluetooth_rounded,
              title: '${ble['name']}',
              subtitle: connected
                  ? 'Connected to the phone'
                  : ble['advertising'] == true
                  ? 'Advertising, the phone can see it'
                  : 'Not advertising',
              trailing: OmniButton.ghost(
                key: const ValueKey('sim-ble-connect'),
                label: connected ? 'Disconnect' : 'Connect',
                expand: false,
                onPressed: connected || ble['advertising'] == true
                    ? () => controller.bleConnect(!connected)
                    : null,
              ),
              divider: values.isNotEmpty,
            ),
            for (final (i, MapEntry(:key, :value)) in values.entries.indexed)
              OmniListRow(
                key: ValueKey('sim-ble-char-$key'),
                icon: Symbols.data_object_rounded,
                title: '$value'.isEmpty ? '(empty)' : '$value',
                subtitle:
                    '${_short(key.split('/').last)}: '
                    '${(props[key] as List? ?? const []).join(', ')}',
                divider: i < values.length - 1,
              ),
          ],
        ),
        for (final MapEntry(:key, :value) in props.entries)
          if (connected && (value as List).contains('write')) ...[
            const SizedBox(height: OmniGap.inline),
            OmniSendField(
              label: 'Write to ${_short(key.split('/').last)}',
              fieldKey: ValueKey('sim-ble-write-$key'),
              sendKey: ValueKey('sim-ble-send-$key'),
              onSend: (text) async {
                controller.bleWrite(key, text);
                return true;
              },
            ),
          ],
        if (notes.isNotEmpty) ...[
          const SizedBox(height: OmniGap.inline),
          Text(
            'Last notification: ${notes.last['value']}',
            key: const ValueKey('sim-ble-notified'),
            style: OmniText.captionOf(context),
          ),
        ],
      ],
    );
  }
}

/// A long UUID by its first group, as phone apps show it.
String _short(String uuid) =>
    uuid.length > 12 ? '${uuid.split('-').first}\u2026' : uuid;
