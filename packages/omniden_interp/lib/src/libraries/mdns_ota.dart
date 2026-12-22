import '../board.dart';
import '../natives.dart';
import '../runtime.dart';
import 'network.dart';

/// mDNS names and over-the-air updates.
///
/// `MDNS.begin("name")` makes the board answer `name.local` on the
/// simulated network. ArduinoOTA starts its own mDNS name the way the cores
/// do, and listens for an upload that never comes: the simulator has no
/// computer to send one, so its callbacks are kept and never run.

class MdnsModel {
  MdnsModel(this.m);
  final Machine m;
}

final _mdnsClass = NativeClass(
  'MDNSResponder',
  construct: (c) => c.error('Use the MDNS object.'),
  methods: {
    'begin': NativeFn((c) {
      c.need(1, 2);
      final self = c.selfEv;
      final name = c.text(0);
      return Bound(
        c.t.bool_,
        (s) => (self(s) as MdnsModel).m.hal.network.mdnsBegin(name(s) as String)
            ? 1
            : 0,
      );
    }),
    'addService': NativeFn((c) {
      c.need(3);
      final self = c.selfEv;
      final service = c.text(0), proto = c.text(1);
      final port = c.u16(2);
      return Bound(c.t.bool_, (s) {
        String bare(Object? v) => (v as String).replaceFirst(RegExp('^_'), '');
        (self(s) as MdnsModel).m.hal.network.mdnsAddService(
          bare(service(s)),
          bare(proto(s)),
          port(s) as int,
        );
        return 1;
      });
    }),
    'addServiceTxt': NativeFn((c) => Bound(c.t.bool_, (_) => 1)),
    'setInstanceName': NativeFn((c) => voidCall(c, (_) {})),
    'enableArduino': NativeFn((c) => voidCall(c, (_) {})),
    'update': NativeFn((c) => Bound(c.t.bool_, (_) => 1)),
    'end': NativeFn((c) => voidCall(c, (_) {})),
    'queryService': NativeFn((c) => Bound(c.t.int_, (_) => 0)),
  },
);

/// The port each core's ArduinoOTA listens on.
int _otaPort(Board b) => isEsp32Family(b)
    ? 3232
    : (b.id == 'esp8266' || b.id == 'd1_mini')
    ? 8266
    : 2040;

class OtaModel {
  OtaModel(this.m, this.port);
  final Machine m;
  int port;
  String hostname = '';
  bool started = false;
  final List<CompiledFunction> callbacks = [];
}

OtaModel _ota(Object? o) => o as OtaModel;

NativeFn _otaCallback(int params) => NativeFn((c) {
  c.need(1);
  final self = c.selfEv;
  final fn = c.function(0);
  if (fn.params.length != params) {
    c.error(
      'This ArduinoOTA callback takes $params argument${params == 1 ? '' : 's'}.',
    );
  }
  return voidCall(c, (s) => _ota(self(s)).callbacks.add(fn));
});

final _otaClass = NativeClass(
  'ArduinoOTAClass',
  construct: (c) => c.error('Use the ArduinoOTA object.'),
  methods: {
    'setHostname': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final name = c.text(0);
      return voidCall(c, (s) => _ota(self(s)).hostname = name(s) as String);
    }),
    'getHostname': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.string, (s) => _ota(self(s)).hostname);
    }),
    'setPort': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final port = c.u16(0);
      return voidCall(c, (s) => _ota(self(s)).port = port(s) as int);
    }),
    'setPassword': NativeFn((c) => voidCall(c, (_) {})),
    'setPasswordHash': NativeFn((c) => voidCall(c, (_) {})),
    'setMdnsEnabled': NativeFn((c) => voidCall(c, (_) {})),
    'setRebootOnSuccess': NativeFn((c) => voidCall(c, (_) {})),
    'onStart': _otaCallback(0),
    'onEnd': _otaCallback(0),
    'onProgress': _otaCallback(2),
    'onError': _otaCallback(1),
    'begin': NativeFn((c) {
      c.need(0, 1);
      final self = c.selfEv;
      return voidCall(c, (s) {
        final o = _ota(self(s));
        final net = o.m.hal.network;
        if (o.hostname.isNotEmpty) net.mdnsBegin(o.hostname);
        net.mdnsAddService('arduino', 'tcp', o.port);
        o.started = true;
      });
    }),
    'handle': NativeFn((c) => voidCall(c, (_) {})),
    'end': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _ota(self(s)).started = false);
    }),
    'getCommand': NativeFn((c) => Bound(c.t.int_, (_) => 0)),
  },
);

List<Library> mdnsOtaLibraries(Board b) => [
  Library(
    name: 'mDNS',
    headers: const ['ESPmDNS.h', 'ESP8266mDNS.h', 'LEAmDNS.h'],
    classes: [_mdnsClass],
    objects: {'MDNS': ('MDNSResponder', (m) => MdnsModel(m))},
  ),
  Library(
    name: 'ArduinoOTA',
    headers: const ['ArduinoOTA.h'],
    macros: const {
      'ota_error_t': 'int',
      'OTA_AUTH_ERROR': '0',
      'OTA_BEGIN_ERROR': '1',
      'OTA_CONNECT_ERROR': '2',
      'OTA_RECEIVE_ERROR': '3',
      'OTA_END_ERROR': '4',
      'U_FLASH': '0',
      'U_SPIFFS': '100',
      'U_FS': '100',
    },
    classes: [_otaClass, _mdnsClass],
    objects: {
      'ArduinoOTA': ('ArduinoOTAClass', (m) => OtaModel(m, _otaPort(b))),
      'MDNS': ('MDNSResponder', (m) => MdnsModel(m)),
    },
  ),
];
