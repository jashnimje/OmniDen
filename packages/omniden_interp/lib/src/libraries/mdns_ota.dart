import '../board.dart';
import '../hal.dart';
import '../natives.dart';
import '../runtime.dart';
import 'network.dart';

/// mDNS names and over-the-air updates.
///
/// `MDNS.begin("name")` makes the board answer `name.local` on the
/// simulated network. ArduinoOTA starts its own mDNS name the way the cores
/// do and listens for uploads: when the simulated network sends one, each
/// handle() call moves it on a step, running the sketch's start, progress
/// and end callbacks in order, and the board restarts once it is in. A
/// wrong password runs the error callback with OTA_AUTH_ERROR instead.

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
  String password = '';
  bool started = false;
  bool rebootOnSuccess = true;

  /// The sketch's callbacks, by name: start, end, progress, error.
  final Map<String, CompiledFunction> callbacks = {};

  SimOtaUpload? _upload;
  int _done = 0;
  _OtaStep _step = _OtaStep.idle;

  /// How many progress reports an upload makes, and the time between them.
  static const steps = 10;
  static const stepUs = 150000;

  void _call(String name, [List<Object?> args = const []]) {
    final fn = callbacks[name];
    if (fn != null) m.callUser(fn, args);
  }

  /// One step of an upload, from handle().
  void handle() {
    if (!started) return;
    final net = m.hal.network;
    switch (_step) {
      case _OtaStep.idle:
        final up = net.otaUpload(port);
        if (up == null) return;
        if (password.isNotEmpty && up.password != password) {
          net.otaReport('error');
          _call('error', [0]);
          return;
        }
        _upload = up;
        _done = 0;
        _step = _OtaStep.receiving;
        net.otaReport('start', total: up.size);
        _call('start');
      case _OtaStep.receiving:
        final total = _upload!.size;
        m.advance(stepUs);
        _done += (total + steps - 1) ~/ steps;
        if (_done >= total) {
          _done = total;
          _step = _OtaStep.ending;
        }
        net.otaReport('progress', done: _done, total: total);
        _call('progress', [_done, total]);
      case _OtaStep.ending:
        net.otaReport('end', done: _done, total: _done);
        _step = _OtaStep.rebooting;
        _call('end');
      case _OtaStep.rebooting:
        _step = _OtaStep.idle;
        if (rebootOnSuccess) m.hal.restart();
    }
  }
}

enum _OtaStep { idle, receiving, ending, rebooting }

OtaModel _ota(Object? o) => o as OtaModel;

NativeFn _otaCallback(String name, int params) => NativeFn((c) {
  c.need(1);
  final self = c.selfEv;
  final fn = c.function(0);
  if (fn.params.length != params) {
    c.error(
      'This ArduinoOTA callback takes $params argument${params == 1 ? '' : 's'}.',
    );
  }
  return voidCall(c, (s) => _ota(self(s)).callbacks[name] = fn);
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
    'setPassword': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final pw = c.text(0);
      return voidCall(c, (s) => _ota(self(s)).password = pw(s) as String);
    }),
    'setPasswordHash': NativeFn((c) => voidCall(c, (_) {})),
    'setMdnsEnabled': NativeFn((c) => voidCall(c, (_) {})),
    'setRebootOnSuccess': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final on = c.boolean(0);
      return voidCall(c, (s) => _ota(self(s)).rebootOnSuccess = on(s) == 1);
    }),
    'onStart': _otaCallback('start', 0),
    'onEnd': _otaCallback('end', 0),
    'onProgress': _otaCallback('progress', 2),
    'onError': _otaCallback('error', 1),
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
    'handle': NativeFn(waits: true, (c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _ota(self(s)).handle());
    }),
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
