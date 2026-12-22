import '../board.dart';
import '../core_lib.dart';
import '../errors.dart';
import '../hal.dart';
import '../natives.dart';
import '../runtime.dart';
import '../types.dart';
import 'ble.dart';
import 'mdns_ota.dart';
import 'web_server.dart';
import 'wifi_manager.dart';

/// Wi-Fi, TCP, HTTP and MQTT over the HAL's [SimNetwork], so a sketch that
/// joins Wi-Fi, serves a page or talks to a broker runs against the
/// simulated network.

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

final NativeClass ipClass = NativeClass(
  'IPAddress',
  text: (o) => o.toString(),
  construct: (c) {
    if (c.n == 0) return Bound(ipClass.type, (_) => IpAddr([0, 0, 0, 0]));
    if (c.n == 4) {
      final p = [for (var k = 0; k < 4; k++) c.u8(k)];
      return Bound(
        ipClass.type,
        (s) => IpAddr([for (final e in p) e(s) as int]),
      );
    }
    if (c.n == 1 && c.isText(0)) {
      final t = c.text(0);
      return Bound(ipClass.type, (s) => IpAddr.parse(t(s) as String));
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

/// An address argument: an IPAddress or text.
Ev hostOf(CallCtx c, int i) {
  if (c.type(i) is NativeType) {
    final v = c.raw(i);
    return (s) => v(s).toString();
  }
  return c.text(i);
}

/// The bytes of [n] elements at the pointer [p].
List<int> bytesAt(Object? p, int n, SourceLoc loc) {
  if (p == null) throw RuntimeFault('This reads through a NULL pointer.', loc);
  final ptr = p as Ptr;
  return [for (var k = 0; k < n; k++) (ptr.plus(k).read(loc) as int) & 0xFF];
}

/// Writes [bytes] into the array at [p].
void writeBytes(Object? p, List<int> bytes, IntType elem, SourceLoc loc) {
  if (p == null) throw RuntimeFault('This writes through a NULL pointer.', loc);
  final ptr = p as Ptr;
  for (var k = 0; k < bytes.length; k++) {
    ptr.plus(k).write(elem.wrap(bytes[k]), loc);
  }
}

/// Whether [b] is one of the ESP32 chips, whose cores share the Wi-Fi,
/// web server and BLE libraries.
bool isEsp32Family(Board b) => b.id.startsWith('esp32');

class WifiModel {
  WifiModel(this.m);
  final Machine m;
  int mode = 1;
  String hostname = '';
  String? ssid;
  String password = '';
  IpAddr? staticIp;
  IpAddr? staticGateway;
  IpAddr? staticSubnet;

  /// The last scan's results, or null before any scan.
  List<SimAccessPoint>? scanned;

  SimNetwork get net => m.hal.network;
  int get status => net.wifiStatus(m.millis32);
  bool get connected => status == WifiStatus.connected;

  void join(String ssid, String password) {
    this.ssid = ssid;
    this.password = password;
    net.wifiBegin(ssid, password, m.millis32);
  }

  IpAddr get ip {
    if (!connected) return IpAddr([0, 0, 0, 0]);
    return staticIp ?? IpAddr.parse(net.localIp);
  }

  IpAddr get gateway {
    if (!connected) return IpAddr([0, 0, 0, 0]);
    if (staticGateway case final g?) return g;
    final b = ip.bytes;
    return IpAddr([b[0], b[1], b[2], 1]);
  }

  IpAddr get subnet => !connected
      ? IpAddr([0, 0, 0, 0])
      : (staticSubnet ?? IpAddr([255, 255, 255, 0]));
}

WifiModel _wifi(Object? o) => o as WifiModel;

/// A WiFi method that reads the model and returns [type].
NativeFn _wifiGet(
  CType Function(Types t) type,
  Object? Function(WifiModel w) f,
) => NativeFn((c) {
  final self = c.selfEv;
  return Bound(type(c.t), (s) {
    final w = _wifi(self(s));
    w.m.sync();
    return f(w);
  });
});

NativeFn _true() => NativeFn((c) => Bound(c.t.bool_, (_) => 1));

/// The time a scan of every channel takes, as on the ESP32.
const _scanMs = 1500;

/// The encryption code a scan reports for a network, by core.
int _encryption(Board b, SimAccessPoint ap) {
  if (isEsp32Family(b)) return ap.secure ? 3 : 0;
  return ap.secure ? 4 : 7;
}

final wifiClass = NativeClass(
  'WiFiClass',
  construct: (c) => c.error('Use the WiFi object.'),
  methods: {
    'mode': NativeFn((c) {
      c.need(1, 2);
      final self = c.selfEv;
      final mode = c.int_(0);
      return Bound(c.t.bool_, (s) {
        final w = _wifi(self(s));
        w.mode = mode(s) as int;
        if (w.mode & 2 == 0) w.net.softApStop();
        return 1;
      });
    }),
    'getMode': _wifiGet((t) => t.int_, (w) => w.mode),
    'setHostname': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final name = c.text(0);
      return Bound(c.t.bool_, (s) {
        _wifi(self(s)).hostname = name(s) as String;
        return 1;
      });
    }),
    'hostname': NativeFn((c) {
      final self = c.selfEv;
      if (c.n == 0) {
        return Bound(c.t.string, (s) => _wifi(self(s)).hostname);
      }
      final name = c.text(0);
      return Bound(c.t.bool_, (s) {
        _wifi(self(s)).hostname = name(s) as String;
        return 1;
      });
    }),
    'getHostname': _wifiGet((t) => t.string, (w) => w.hostname),
    'setAutoReconnect': _true(),
    'setAutoConnect': _true(),
    'persistent': NativeFn((c) => voidCall(c, (_) {})),
    'setSleep': _true(),
    'setTxPower': _true(),
    'begin': NativeFn((c) {
      c.need(0, 5);
      final self = c.selfEv;
      final ssid = c.n > 0 ? c.text(0) : null;
      final pass = c.n > 1 ? c.text(1) : (_) => '';
      return Bound(c.t.int_, (s) {
        final w = _wifi(self(s));
        w.m.sync();
        if (ssid != null) {
          w.join(ssid(s) as String, pass(s) as String);
        } else if (w.net.savedNetwork case (final n, final p)) {
          w.join(n, p);
        } else if (w.ssid case final n?) {
          w.join(n, w.password);
        }
        return w.status;
      });
    }),
    'disconnect': NativeFn((c) {
      c.need(0, 2);
      final self = c.selfEv;
      final erase = c.n > 1 ? c.boolean(1) : (_) => 0;
      return Bound(c.t.bool_, (s) {
        final w = _wifi(self(s));
        w.net.wifiDisconnect();
        if (erase(s) == 1) w.net.forgetSavedNetwork();
        return 1;
      });
    }),
    'reconnect': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.bool_, (s) {
        final w = _wifi(self(s));
        final n = w.ssid;
        if (n == null) return 0;
        w.m.sync();
        w.join(n, w.password);
        return 1;
      });
    }),
    'waitForConnectResult': NativeFn(waits: true, (c) {
      c.need(0, 1);
      final self = c.selfEv;
      final limit = c.intOr(0, 60000, c.t.ulong);
      return Bound(c.t.uchar, (s) {
        final w = _wifi(self(s));
        final m = w.m;
        final start = m.now;
        final timeoutUs = (limit(s) as int) * 1000;
        m.startWait(
          PollTask(m, 100000, (task) {
            final st = w.status;
            if (st == WifiStatus.connected ||
                st == WifiStatus.noSsid ||
                st == WifiStatus.connectFailed ||
                m.hal.micros - start >= timeoutUs) {
              task.result = st;
              return true;
            }
            return false;
          })..wakeAt = m.hal.micros,
        );
        return null;
      });
    }),
    'status': _wifiGet((t) => t.int_, (w) => w.status),
    'isConnected': _wifiGet((t) => t.bool_, (w) => w.connected ? 1 : 0),
    'config': NativeFn((c) {
      c.need(1, 5);
      final self = c.selfEv;
      final args = [for (var k = 0; k < c.n; k++) c.raw(k)];
      return Bound(c.t.bool_, (s) {
        final w = _wifi(self(s));
        final v = [for (final a in args) a(s) as IpAddr];
        w.staticIp = v[0];
        if (v.length > 1) w.staticGateway = v[1];
        if (v.length > 2) w.staticSubnet = v[2];
        return 1;
      });
    }),
    'localIP': _wifiGet((_) => ipClass.type, (w) => w.ip),
    'gatewayIP': _wifiGet((_) => ipClass.type, (w) => w.gateway),
    'dnsIP': _wifiGet((_) => ipClass.type, (w) => w.gateway),
    'subnetMask': _wifiGet((_) => ipClass.type, (w) => w.subnet),
    'macAddress': NativeFn((c) {
      c.need(0, 1);
      final self = c.selfEv;
      if (c.n == 0) {
        return Bound(c.t.string, (s) => _wifi(self(s)).net.macAddress);
      }
      final p = c.raw(0);
      final loc = c.loc;
      final elem = c.t.uchar;
      return Bound(PointerType(elem), (s) {
        final mac = _wifi(self(s)).net.macAddress;
        final bytes = [
          for (final h in mac.split(':')) int.tryParse(h, radix: 16) ?? 0,
        ];
        writeBytes(p(s), bytes, elem, loc);
        return p(s);
      });
    }),
    'SSID': NativeFn((c) {
      c.need(0, 1);
      final self = c.selfEv;
      if (c.n == 0) {
        return Bound(c.t.string, (s) {
          final w = _wifi(self(s));
          return w.connected ? w.net.ssid : (w.ssid ?? '');
        });
      }
      final i = c.int_(0);
      return Bound(c.t.string, (s) => _scanned(self(s), i(s))?.ssid ?? '');
    }),
    'RSSI': NativeFn((c) {
      c.need(0, 1);
      final self = c.selfEv;
      if (c.n == 0) {
        return Bound(c.t.schar, (s) {
          final w = _wifi(self(s));
          return w.connected ? w.net.rssi.toSigned(8) : 0;
        });
      }
      final i = c.int_(0);
      return Bound(c.t.long, (s) => _scanned(self(s), i(s))?.rssi ?? 0);
    }),
    'channel': NativeFn((c) {
      c.need(0, 1);
      final self = c.selfEv;
      final i = c.intOr(0, -1, c.t.int_);
      return Bound(c.t.long, (s) {
        final idx = i(s) as int;
        if (idx < 0) return 0;
        return _scanned(self(s), idx)?.channel ?? 0;
      });
    }),
    'encryptionType': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final i = c.int_(0);
      final b = c.board;
      return Bound(c.t.int_, (s) {
        final ap = _scanned(self(s), i(s));
        return ap == null ? 0 : _encryption(b, ap);
      });
    }),
    'scanNetworks': NativeFn(waits: true, (c) {
      c.need(0, 5);
      final self = c.selfEv;
      return Bound(c.t.short, (s) {
        final w = _wifi(self(s));
        final m = w.m;
        final found = w.net.scan();
        m.startWait(DelayTask(m.now + _scanMs * 1000)..result = found.length);
        w.scanned = found;
        return null;
      });
    }),
    'scanComplete': _wifiGet((t) => t.short, (w) => w.scanned?.length ?? -2),
    'scanDelete': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _wifi(self(s)).scanned = null);
    }),
    'softAP': NativeFn((c) {
      c.need(1, 5);
      final self = c.selfEv;
      final ssid = c.text(0);
      final pass = c.n > 1 ? c.text(1) : (_) => '';
      return Bound(c.t.bool_, (s) {
        final w = _wifi(self(s));
        w.mode |= 2;
        return w.net.softAp(ssid(s) as String, (pass(s) ?? '') as String)
            ? 1
            : 0;
      });
    }),
    'softAPConfig': _true(),
    'softAPIP': _wifiGet(
      (_) => ipClass.type,
      (w) => IpAddr.parse(w.net.softApIp),
    ),
    'softAPgetStationNum': _wifiGet(
      (t) => t.uchar,
      (w) => w.net.softApStations,
    ),
    'softAPmacAddress': _wifiGet((t) => t.string, (w) => w.net.macAddress),
    'softAPdisconnect': NativeFn((c) {
      c.need(0, 1);
      final self = c.selfEv;
      return Bound(c.t.bool_, (s) {
        final w = _wifi(self(s));
        w.net.softApStop();
        w.mode &= ~2;
        return 1;
      });
    }),
  },
);

SimAccessPoint? _scanned(Object? self, Object? i) {
  final list = _wifi(self).scanned;
  final idx = i as int;
  if (list == null || idx < 0 || idx >= list.length) return null;
  return list[idx];
}

/// A served request seen through WiFiServer: the request as the bytes a
/// client sent, and the answer the sketch prints back.
class ServedRequest {
  ServedRequest(this.request) : inbox = List.of(_requestBytes(request));
  final SimHttpRequest request;
  final List<int> inbox;
  final List<int> answer = [];
  bool open = true;

  static List<int> _requestBytes(SimHttpRequest r) {
    final query = r.method == 'GET' && r.args.isNotEmpty
        ? '?${[for (final e in r.args.entries) '${e.key}=${e.value}'].join('&')}'
        : '';
    final sb = StringBuffer('${r.method} ${r.path}$query HTTP/1.1\r\n');
    for (final e in r.headers.entries) {
      sb.write('${e.key}: ${e.value}\r\n');
    }
    if (r.body.isNotEmpty) sb.write('Content-Length: ${r.body.length}\r\n');
    sb.write('\r\n${r.body}');
    return sb.toString().codeUnits;
  }
}

/// A TCP connection: one the sketch opened, or one a client made to the
/// sketch's WiFiServer.
class WifiClientModel {
  WifiClientModel(this.m);
  final Machine m;
  int handle = -1;
  String remote = '0.0.0.0';
  int timeoutMs = 1000;
  ServedRequest? served;

  SimNetwork get net => m.hal.network;

  bool get connected {
    final r = served;
    if (r != null) return r.open;
    return handle >= 0 && net.tcpConnected(handle);
  }

  int available() {
    final r = served;
    if (r != null) return r.inbox.length;
    return handle >= 0 ? net.tcpAvailable(handle) : 0;
  }

  int read() {
    final r = served;
    if (r != null) return r.inbox.isEmpty ? -1 : r.inbox.removeAt(0);
    if (handle < 0) return -1;
    final b = net.tcpRead(handle, 1);
    return b.isEmpty ? -1 : b.first;
  }

  int peek() {
    final r = served;
    if (r != null) return r.inbox.isEmpty ? -1 : r.inbox.first;
    if (handle < 0 || net.tcpAvailable(handle) == 0) return -1;
    // A connection has no peek, so the byte is read and kept.
    _peeked ??= net.tcpRead(handle, 1).first;
    return _peeked!;
  }

  int? _peeked;

  int takeByte() {
    final p = _peeked;
    if (p != null) {
      _peeked = null;
      return p;
    }
    return read();
  }

  int get waiting => available() + (_peeked == null ? 0 : 1);

  void write(List<int> bytes) {
    m.sync();
    final r = served;
    if (r != null) {
      if (r.open) r.answer.addAll(bytes);
      return;
    }
    if (handle >= 0) net.tcpWrite(handle, bytes);
  }

  void stop() {
    final r = served;
    if (r != null) {
      if (r.open) {
        r.open = false;
        _answer(r);
      }
      return;
    }
    if (handle >= 0) net.tcpClose(handle);
    handle = -1;
  }

  /// Sends what the sketch printed as the answer to the request: a status
  /// line and headers when it wrote them, and the rest as the body.
  void _answer(ServedRequest r) {
    final text = String.fromCharCodes(r.answer);
    var status = 200;
    var type = '';
    final headers = <String, String>{};
    var body = text;
    final status1 = RegExp(r'^HTTP/1\.[01] (\d{3})').firstMatch(text);
    if (status1 != null) {
      status = int.parse(status1.group(1)!);
      final end = text.indexOf('\r\n\r\n');
      final head = end < 0 ? text : text.substring(0, end);
      body = end < 0 ? '' : text.substring(end + 4);
      for (final line in head.split('\r\n').skip(1)) {
        final colon = line.indexOf(':');
        if (colon <= 0) continue;
        final k = line.substring(0, colon).trim();
        final v = line.substring(colon + 1).trim();
        if (k.toLowerCase() == 'content-type') {
          type = v;
        } else {
          headers[k] = v;
        }
      }
    }
    net.serverRespond(r.request.id, status, type, body, headers: headers);
  }
}

WifiClientModel _client(Object? o) => o as WifiClientModel;

/// Stream reads that wait for bytes, up to the client's timeout.
void _clientReadUntil(WifiClientModel cl, int term) {
  final m = cl.m;
  final sb = StringBuffer();
  var last = m.now;
  m.startWait(
    PollTask(m, 1000, (task) {
      while (cl.waiting > 0) {
        final ch = cl.takeByte();
        last = m.hal.micros;
        if (ch == term) {
          task.result = sb.toString();
          return true;
        }
        sb.writeCharCode(ch & 0xFF);
      }
      if (m.hal.micros - last >= cl.timeoutMs * 1000 ||
          (!cl.connected && cl.waiting == 0)) {
        task.result = sb.toString();
        return true;
      }
      return false;
    })..wakeAt = m.hal.micros,
  );
}

final wifiClientClass = NativeClass(
  'WiFiClient',
  construct: (c) {
    final m = c.m;
    return Bound(c.t.void_, (_) => WifiClientModel(m));
  },
  truthy: (o) => _client(o).connected,
  methods: {
    'connect': NativeFn((c) {
      c.need(2, 3);
      final self = c.selfEv;
      final host = hostOf(c, 0);
      final port = c.u16(1);
      return Bound(c.t.int_, (s) {
        final cl = _client(self(s));
        cl.m.sync();
        if (cl.handle >= 0) cl.net.tcpClose(cl.handle);
        final h = host(s) as String;
        cl.handle = cl.net.tcpConnect(h, port(s) as int);
        cl.remote = cl.handle < 0 ? '0.0.0.0' : h;
        return cl.handle < 0 ? 0 : 1;
      });
    }),
    'connected': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.uchar, (s) {
        final cl = _client(self(s));
        cl.m.sync();
        return cl.connected || cl.waiting > 0 ? 1 : 0;
      });
    }),
    'stop': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) => _client(self(s)).stop());
    }),
    'flush': NativeFn((c) => voidCall(c, (_) {})),
    'setNoDelay': NativeFn((c) => voidCall(c, (_) {})),
    'setInsecure': NativeFn((c) => voidCall(c, (_) {})),
    'setCACert': NativeFn((c) => voidCall(c, (_) {})),
    'setTimeout': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final ms = c.ulong(0);
      return voidCall(c, (s) => _client(self(s)).timeoutMs = ms(s) as int);
    }),
    'available': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.int_, (s) {
        final cl = _client(self(s));
        cl.m.sync();
        return cl.waiting;
      });
    }),
    'read': NativeFn((c) {
      c.need(0, 2);
      final self = c.selfEv;
      if (c.n == 0) {
        return Bound(c.t.int_, (s) {
          final cl = _client(self(s));
          cl.m.sync();
          return cl.takeByte();
        });
      }
      final p = c.raw(0);
      final len = c.ulong(1);
      final loc = c.loc;
      final elem = c.t.uchar;
      return Bound(c.t.int_, (s) {
        final cl = _client(self(s));
        cl.m.sync();
        final out = <int>[];
        final want = len(s) as int;
        while (out.length < want && cl.waiting > 0) {
          out.add(cl.takeByte());
        }
        if (out.isEmpty) return -1;
        writeBytes(p(s), out, elem, loc);
        return out.length;
      });
    }),
    'peek': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.int_, (s) => _client(self(s)).peek());
    }),
    'readStringUntil': NativeFn(waits: true, (c) {
      c.need(1);
      final self = c.selfEv;
      final term = c.int_(0);
      return Bound(c.t.string, (s) {
        _clientReadUntil(_client(self(s)), (term(s) as int) & 0xFF);
        return null;
      });
    }),
    'readString': NativeFn(waits: true, (c) {
      final self = c.selfEv;
      return Bound(c.t.string, (s) {
        _clientReadUntil(_client(self(s)), -1);
        return null;
      });
    }),
    'readBytes': NativeFn(waits: true, (c) {
      c.need(2);
      final self = c.selfEv;
      final p = c.raw(0);
      final len = c.ulong(1);
      final loc = c.loc;
      final elem = c.t.char;
      return Bound(c.t.sizeT, (s) {
        final cl = _client(self(s));
        final want = len(s) as int;
        final ptr = p(s);
        final m = cl.m;
        final got = <int>[];
        var last = m.now;
        m.startWait(
          PollTask(m, 1000, (task) {
            while (got.length < want && cl.waiting > 0) {
              got.add(cl.takeByte());
              last = m.hal.micros;
            }
            if (got.length >= want ||
                m.hal.micros - last >= cl.timeoutMs * 1000 ||
                (!cl.connected && cl.waiting == 0)) {
              writeBytes(ptr, got, elem, loc);
              task.result = got.length;
              return true;
            }
            return false;
          })..wakeAt = m.hal.micros,
        );
        return null;
      });
    }),
    'remoteIP': NativeFn((c) {
      final self = c.selfEv;
      return Bound(ipClass.type, (s) => IpAddr.parse(_client(self(s)).remote));
    }),
    ...printMethods((self, text) => _client(self).write(text.codeUnits)),
  },
);

/// WiFiServer: a TCP server whose clients are the requests that reach the
/// board's port, each read as the bytes a browser sends.
class WifiServerModel {
  WifiServerModel(this.m, this.port);
  final Machine m;
  final int port;
}

final wifiServerClass = NativeClass(
  'WiFiServer',
  construct: (c) {
    c.need(0, 2);
    final m = c.m;
    final port = c.intOr(c.n == 2 ? 1 : 0, 80, c.t.ushort);
    if (c.n == 2 && c.type(0) is! NativeType) {
      c.error('WiFiServer takes a port, or an address and a port.');
    }
    return Bound(c.t.void_, (s) => WifiServerModel(m, port(s) as int));
  },
  methods: {
    'begin': NativeFn((c) {
      c.need(0, 1);
      final self = c.selfEv;
      return voidCall(c, (s) {
        final w = self(s) as WifiServerModel;
        w.m.hal.network.serverBegin(w.port);
      });
    }),
    'setNoDelay': NativeFn((c) => voidCall(c, (_) {})),
    'stop': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) {
        final w = self(s) as WifiServerModel;
        w.m.hal.network.serverStop(w.port);
      });
    }),
    'available': _accept,
    'accept': _accept,
  },
);

final _accept = NativeFn((c) {
  final self = c.selfEv;
  return Bound(wifiClientClass.type, (s) {
    final w = self(s) as WifiServerModel;
    w.m.sync();
    final cl = WifiClientModel(w.m);
    final r = w.m.hal.network.serverNextRequest(w.port);
    if (r != null) {
      cl.served = ServedRequest(r);
      cl.remote = r.client;
    }
    return cl;
  });
});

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

const wifiMacros = {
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
  'WIFI_SCAN_RUNNING': '(-1)',
  'WIFI_SCAN_FAILED': '(-2)',
};

/// The encryption names a scan reports, which differ by core.
Map<String, String> encryptionMacros(Board b) => isEsp32Family(b)
    ? const {
        'WIFI_AUTH_OPEN': '0',
        'WIFI_AUTH_WEP': '1',
        'WIFI_AUTH_WPA_PSK': '2',
        'WIFI_AUTH_WPA2_PSK': '3',
        'WIFI_AUTH_WPA_WPA2_PSK': '4',
      }
    : const {
        'ENC_TYPE_WEP': '5',
        'ENC_TYPE_TKIP': '2',
        'ENC_TYPE_CCMP': '4',
        'ENC_TYPE_NONE': '7',
        'ENC_TYPE_AUTO': '8',
      };

List<Library> networkLibraries(Board b) => [
  Library(
    name: 'WiFi',
    headers: const [
      'WiFi.h',
      'ESP8266WiFi.h',
      'WiFiClient.h',
      'WiFiClientSecure.h',
      'WiFiServer.h',
    ],
    macros: {...wifiMacros, ...encryptionMacros(b)},
    classes: [wifiClass, wifiClientClass, wifiServerClass, ipClass],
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
  ...webServerLibraries(b),
  ...mdnsOtaLibraries(b),
  wifiManagerLibrary(b),
  if (isEsp32Family(b)) bleLibrary,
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
