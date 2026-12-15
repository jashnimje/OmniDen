import '../board.dart';
import '../core_lib.dart';
import '../natives.dart';
import '../runtime.dart';
import '../types.dart';

/// Wi-Fi, HTTP and MQTT as stubs over the HAL's [SimNetwork], so a sketch
/// that joins Wi-Fi and talks to a broker runs against the simulated
/// network.

class IpAddr {
  IpAddr(this.bytes);
  final List<int> bytes;

  static IpAddr parse(String s) {
    final parts = s.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    while (parts.length < 4) {
      parts.add(0);
    }
    return IpAddr(parts.take(4).map((b) => b & 0xFF).toList());
  }

  @override
  String toString() => bytes.join('.');
}

final ipClass = NativeClass(
  'IPAddress',
  text: (o) => o.toString(),
  construct: (c) {
    if (c.n == 0) return Bound(c.t.void_, (_) => IpAddr([0, 0, 0, 0]));
    if (c.n == 4) {
      final p = [for (var k = 0; k < 4; k++) c.u8(k)];
      return Bound(c.t.void_, (s) => IpAddr([for (final e in p) e(s) as int]));
    }
    if (c.n == 1 && c.isText(0)) {
      final t = c.text(0);
      return Bound(c.t.void_, (s) => IpAddr.parse(t(s) as String));
    }
    c.error(
      'IPAddress takes four numbers, such as IPAddress(192, 168, 1, 10).',
    );
  },
  methods: {
    'toString': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.string, (s) => self(s).toString());
    }),
  },
);

class WifiModel {
  WifiModel(this.m);
  final Machine m;
}

class WifiClientModel {
  WifiClientModel(this.m);
  final Machine m;
}

WifiModel _wifi(Object? o) => o as WifiModel;

final wifiClass = NativeClass(
  'WiFiClass',
  construct: (c) => c.error('Use the WiFi object.'),
  methods: {
    'mode': NativeFn((c) => Bound(c.t.bool_, (_) => 1)),
    'setHostname': NativeFn((c) => Bound(c.t.bool_, (_) => 1)),
    'hostname': NativeFn((c) => Bound(c.t.bool_, (_) => 1)),
    'setAutoReconnect': NativeFn((c) => Bound(c.t.bool_, (_) => 1)),
    'persistent': NativeFn((c) => voidCall(c, (_) {})),
    'setSleep': NativeFn((c) => Bound(c.t.bool_, (_) => 1)),
    'begin': NativeFn((c) {
      c.need(1, 5);
      final self = c.selfEv;
      final ssid = c.text(0);
      final pass = c.n > 1 ? c.text(1) : (_) => '';
      return Bound(c.t.int_, (s) {
        final w = _wifi(self(s));
        w.m.hal.network.wifiBegin(
          ssid(s) as String,
          pass(s) as String,
          w.m.millis32,
        );
        return w.m.hal.network.wifiStatus(w.m.millis32);
      });
    }),
    'disconnect': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.bool_, (s) {
        _wifi(self(s)).m.hal.network.wifiDisconnect();
        return 1;
      });
    }),
    'reconnect': NativeFn((c) => Bound(c.t.bool_, (_) => 1)),
    'status': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.int_, (s) {
        final w = _wifi(self(s));
        return w.m.hal.network.wifiStatus(w.m.millis32);
      });
    }),
    'isConnected': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.bool_, (s) {
        final w = _wifi(self(s));
        return w.m.hal.network.wifiStatus(w.m.millis32) == 3 ? 1 : 0;
      });
    }),
    'localIP': NativeFn((c) {
      final self = c.selfEv;
      return Bound(
        ipClass.type,
        (s) => IpAddr.parse(_wifi(self(s)).m.hal.network.localIp),
      );
    }),
    'macAddress': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.string, (s) => _wifi(self(s)).m.hal.network.macAddress);
    }),
    'SSID': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.string, (s) => _wifi(self(s)).m.hal.network.ssid);
    }),
    'RSSI': NativeFn((c) {
      final self = c.selfEv;
      return Bound(
        c.t.schar,
        (s) => _wifi(self(s)).m.hal.network.rssi.toSigned(8),
      );
    }),
  },
);

final wifiClientClass = NativeClass(
  'WiFiClient',
  construct: (c) {
    final m = c.m;
    return Bound(c.t.void_, (_) => WifiClientModel(m));
  },
  truthy: (_) => false,
  methods: {
    'connect': NativeFn((c) => Bound(c.t.int_, (_) => 0)),
    'connected': NativeFn((c) => Bound(c.t.uchar, (_) => 0)),
    'stop': NativeFn((c) => voidCall(c, (_) {})),
    'available': NativeFn((c) => Bound(c.t.int_, (_) => 0)),
    'read': NativeFn((c) => Bound(c.t.int_, (_) => -1)),
    'setInsecure': NativeFn((c) => voidCall(c, (_) {})),
    ...printMethods((_, _) {}),
  },
);

class HttpModel {
  HttpModel(this.m);
  final Machine m;
  String url = '';
  final headers = <String, String>{};
  String body = '';
  int size = -1;
}

HttpModel _http(Object? o) => o as HttpModel;

NativeFn _request(String method, {required bool hasBody}) => NativeFn((c) {
  final self = c.selfEv;
  final body = hasBody ? c.text(0) : null;
  return Bound(c.t.int_, (s) {
    final h = _http(self(s));
    h.m.sync();
    final r = h.m.hal.network.httpRequest(
      method,
      h.url,
      headers: Map.of(h.headers),
      body: body?.call(s) as String?,
    );
    h.body = r.body;
    h.size = r.body.length;
    return r.status;
  });
});

final httpClass = NativeClass(
  'HTTPClient',
  construct: (c) {
    final m = c.m;
    return Bound(c.t.void_, (_) => HttpModel(m));
  },
  methods: {
    'begin': NativeFn((c) {
      c.need(1, 2);
      final self = c.selfEv;
      final url = c.text(c.n - 1);
      return Bound(c.t.bool_, (s) {
        final h = _http(self(s));
        h.url = url(s) as String;
        h.headers.clear();
        return 1;
      });
    }),
    'addHeader': NativeFn((c) {
      c.need(2, 4);
      final self = c.selfEv;
      final k = c.text(0), v = c.text(1);
      return voidCall(
        c,
        (s) => _http(self(s)).headers[k(s) as String] = v(s) as String,
      );
    }),
    'setTimeout': NativeFn((c) => voidCall(c, (_) {})),
    'setReuse': NativeFn((c) => voidCall(c, (_) {})),
    'GET': _request('GET', hasBody: false),
    'POST': _request('POST', hasBody: true),
    'PUT': _request('PUT', hasBody: true),
    'PATCH': _request('PATCH', hasBody: true),
    'getString': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.string, (s) => _http(self(s)).body);
    }),
    'getSize': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.int_, (s) => _http(self(s)).size);
    }),
    'end': NativeFn((c) => voidCall(c, (_) {})),
    'errorToString': NativeFn((c) {
      final v = c.int_(0);
      return Bound(
        c.t.string,
        (s) => switch (v(s) as int) {
          -1 => 'connection refused',
          -2 => 'send header failed',
          -3 => 'send payload failed',
          -4 => 'not connected',
          -5 => 'connection lost',
          -6 => 'no stream',
          -7 => 'no HTTP server',
          -8 => 'too less ram',
          -9 => 'Transfer-Encoding not supported',
          -10 => 'Stream write error',
          -11 => 'read Timeout',
          _ => '',
        },
      );
    }),
  },
);

class MqttModel {
  MqttModel(this.m);
  final Machine m;
  String host = '';
  int port = 1883;
  CompiledFunction? callback;
}

MqttModel _mq(Object? o) => o as MqttModel;

List<int> _payloadBytes(Object? p, int n) {
  final ptr = p as Ptr;
  return [for (var k = 0; k < n; k++) (ptr.plus(k).read(null) as int) & 0xFF];
}

final mqttClass = NativeClass(
  'PubSubClient',
  construct: (c) {
    final m = c.m;
    return Bound(c.t.void_, (_) => MqttModel(m));
  },
  methods: {
    'setServer': NativeFn((c) {
      c.need(2);
      final self = c.selfEv;
      final host = c.text(0);
      final port = c.u16(1);
      return voidCall(c, (s) {
        final q = _mq(self(s));
        q.host = host(s) as String;
        q.port = port(s) as int;
      });
    }),
    'setCallback': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final fn = c.function(0);
      if (fn.params.length != 3) {
        c.error(
          'The MQTT callback must take (char* topic, byte* payload, unsigned int length).',
        );
      }
      return voidCall(c, (s) => _mq(self(s)).callback = fn);
    }),
    'setKeepAlive': NativeFn((c) => voidCall(c, (_) {})),
    'setSocketTimeout': NativeFn((c) => voidCall(c, (_) {})),
    'setBufferSize': NativeFn((c) => Bound(c.t.bool_, (_) => 1)),
    'setClient': NativeFn((c) => voidCall(c, (_) {})),
    'connect': NativeFn((c) {
      c.need(1, 8);
      final self = c.selfEv;
      final id = c.text(0);
      final user = c.n >= 3 && c.isText(1) ? c.text(1) : null;
      final pass = c.n >= 3 && c.isText(2) ? c.text(2) : null;
      return Bound(c.t.bool_, (s) {
        final q = _mq(self(s));
        q.m.sync();
        String? u = user?.call(s) as String?;
        String? p = pass?.call(s) as String?;
        if (u != null && u.isEmpty) u = null;
        if (p != null && p.isEmpty) p = null;
        return q.m.hal.network.mqttConnect(
              q.host,
              q.port,
              id(s) as String,
              user: u,
              password: p,
            )
            ? 1
            : 0;
      });
    }),
    'disconnect': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _mq(self(s)).m.hal.network.mqttDisconnect());
    }),
    'connected': NativeFn((c) {
      final self = c.selfEv;
      return Bound(
        c.t.bool_,
        (s) => _mq(self(s)).m.hal.network.mqttConnected ? 1 : 0,
      );
    }),
    'state': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.int_, (s) => _mq(self(s)).m.hal.network.mqttState);
    }),
    'publish': NativeFn((c) {
      c.need(2, 4);
      final self = c.selfEv;
      final topic = c.text(0);
      final Ev payload;
      Ev retained = (_) => 0;
      if (c.n >= 3 && c.type(2) is IntType && !(c.type(2) as IntType).isBool) {
        final p = c.raw(1);
        final n = c.uint(2);
        payload = (s) => _payloadBytes(p(s), n(s) as int);
        if (c.n == 4) retained = c.boolean(3);
      } else {
        final t = c.text(1);
        payload = (s) => (t(s) as String).codeUnits;
        if (c.n == 3) retained = c.boolean(2);
      }
      return Bound(c.t.bool_, (s) {
        final q = _mq(self(s));
        q.m.sync();
        return q.m.hal.network.mqttPublish(
              topic(s) as String,
              payload(s) as List<int>,
              retained: retained(s) == 1,
            )
            ? 1
            : 0;
      });
    }),
    'subscribe': NativeFn((c) {
      c.need(1, 2);
      final self = c.selfEv;
      final topic = c.text(0);
      return Bound(
        c.t.bool_,
        (s) => _mq(self(s)).m.hal.network.mqttSubscribe(topic(s) as String)
            ? 1
            : 0,
      );
    }),
    'unsubscribe': NativeFn((c) {
      final self = c.selfEv;
      final topic = c.text(0);
      return Bound(
        c.t.bool_,
        (s) => _mq(self(s)).m.hal.network.mqttUnsubscribe(topic(s) as String)
            ? 1
            : 0,
      );
    }),
    'loop': NativeFn(waits: true, (c) {
      final self = c.selfEv;
      final ch = c.t.char;
      return Bound(c.t.bool_, (s) {
        final q = _mq(self(s));
        final net = q.m.hal.network;
        if (!net.mqttConnected) return 0;
        final msg = net.mqttNextMessage();
        final cb = q.callback;
        if (msg != null && cb != null) {
          final topic = cStringList(msg.topic, ch);
          final payload = List<Object?>.of(msg.payload.map((b) => b & 0xFF))
            ..add(0);
          q.m.callUser(cb, [
            Ptr(topic, 0),
            Ptr(payload, 0),
            msg.payload.length,
          ]);
        }
        return 1;
      });
    }),
  },
);

const _wifiMacros = {
  'WL_IDLE_STATUS': '0',
  'WL_NO_SSID_AVAIL': '1',
  'WL_SCAN_COMPLETED': '2',
  'WL_CONNECTED': '3',
  'WL_CONNECT_FAILED': '4',
  'WL_CONNECTION_LOST': '5',
  'WL_DISCONNECTED': '6',
  'WIFI_OFF': '0',
  'WIFI_STA': '1',
  'WIFI_AP': '2',
  'WIFI_AP_STA': '3',
};

List<Library> networkLibraries(Board b) => [
  Library(
    name: 'WiFi',
    headers: const [
      'WiFi.h',
      'ESP8266WiFi.h',
      'WiFiClient.h',
      'WiFiClientSecure.h',
    ],
    macros: _wifiMacros,
    classes: [wifiClass, wifiClientClass, ipClass],
    objects: {'WiFi': ('WiFiClass', (m) => WifiModel(m))},
  ),
  Library(
    name: 'HTTPClient',
    headers: const ['HTTPClient.h', 'ESP8266HTTPClient.h'],
    macros: const {
      'HTTP_CODE_OK': '200',
      'HTTP_CODE_CREATED': '201',
      'HTTP_CODE_NO_CONTENT': '204',
      'HTTP_CODE_MOVED_PERMANENTLY': '301',
      'HTTP_CODE_BAD_REQUEST': '400',
      'HTTP_CODE_UNAUTHORIZED': '401',
      'HTTP_CODE_NOT_FOUND': '404',
      'HTTP_CODE_INTERNAL_SERVER_ERROR': '500',
      'HTTPC_ERROR_CONNECTION_REFUSED': '(-1)',
    },
    classes: [httpClass, wifiClientClass, ipClass],
  ),
  Library(
    name: 'PubSubClient',
    headers: const ['PubSubClient.h'],
    macros: const {
      'MQTT_CONNECTION_TIMEOUT': '-4',
      'MQTT_CONNECTION_LOST': '-3',
      'MQTT_CONNECT_FAILED': '-2',
      'MQTT_DISCONNECTED': '-1',
      'MQTT_CONNECTED': '0',
      'MQTT_MAX_PACKET_SIZE': '256',
    },
    classes: [mqttClass, wifiClientClass, ipClass],
  ),
];
