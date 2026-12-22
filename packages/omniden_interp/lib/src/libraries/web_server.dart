import '../board.dart';
import '../hal.dart';
import '../natives.dart';
import '../runtime.dart';
import '../types.dart';
import 'network.dart';

/// The board's web server: `WebServer` on the ESP32 and the Pico W, and
/// `ESP8266WebServer` on the ESP8266. Requests come from the simulated
/// network's clients through [SimNetwork.serverNextRequest], one for each
/// `handleClient()`, and the handler's answer goes back with
/// [SimNetwork.serverRespond].

class _Route {
  _Route(this.uri, this.method, this.fn);
  final String uri;
  final int method;
  final CompiledFunction fn;
}

class _WebServerModel {
  _WebServerModel(this.m, this.port, this.methods);
  final Machine m;
  int port;
  final _Methods methods;
  final List<_Route> routes = [];
  CompiledFunction? notFound;

  SimHttpRequest? current;
  Map<String, String> args = const {};
  bool answered = true;
  bool cors = false;

  final Map<String, String> headers = {};
  int? contentLength;

  /// An answer whose length was not known, waiting for its last
  /// `sendContent("")`: (status, type, body so far).
  (int, String, StringBuffer)? streaming;

  SimNetwork get net => m.hal.network;

  String get uri => current?.path ?? '';

  void respond(int status, String type, String body) {
    final r = current;
    if (r == null || answered) return;
    if (contentLength == _unknownLength) {
      streaming = (status, type, StringBuffer(body));
      return;
    }
    _send(r, status, type, body);
  }

  void _send(SimHttpRequest r, int status, String type, String body) {
    if (cors) headers['Access-Control-Allow-Origin'] = '*';
    net.serverRespond(r.id, status, type, body, headers: Map.of(headers));
    answered = true;
    streaming = null;
  }

  void content(String text) {
    final st = streaming;
    final r = current;
    if (st == null || r == null || answered) return;
    if (text.isEmpty) {
      _send(r, st.$1, st.$2, st.$3.toString());
      return;
    }
    st.$3.write(text);
  }

  /// A streamed answer the sketch never closed is sent when the next
  /// request is taken, as the library ends it when the client goes.
  void finish() {
    final st = streaming;
    final r = current;
    if (st != null && r != null && !answered) {
      _send(r, st.$1, st.$2, st.$3.toString());
    }
  }

  String? header(String name) {
    final want = name.toLowerCase();
    for (final e in current?.headers.entries ?? <MapEntry<String, String>>[]) {
      if (e.key.toLowerCase() == want) return e.value;
    }
    return null;
  }
}

/// `CONTENT_LENGTH_UNKNOWN`, a size_t of -1 on the 32-bit boards.
const _unknownLength = 0xFFFFFFFF;

/// The numbers the cores give the HTTP methods. The ESP32 core takes them
/// from its HTTP parser; the ESP8266 and Pico cores number their own.
class _Methods {
  const _Methods(this.byName, this.any);
  final Map<String, int> byName;
  final int any;
}

const _esp32Methods = _Methods({
  'DELETE': 0,
  'GET': 1,
  'HEAD': 2,
  'POST': 3,
  'PUT': 4,
  'OPTIONS': 6,
  'PATCH': 28,
}, 255);

const _ownMethods = _Methods({
  'GET': 1,
  'HEAD': 2,
  'POST': 3,
  'PUT': 4,
  'PATCH': 5,
  'DELETE': 6,
  'OPTIONS': 7,
}, 0);

_Methods _methodsOf(Board b) => isEsp32Family(b) ? _esp32Methods : _ownMethods;

_WebServerModel _ws(Object? o) => o as _WebServerModel;

/// The arguments a handler reads: the query and form fields, and the body
/// as `plain` when it is not a form.
Map<String, String> _argsOf(SimHttpRequest r) {
  final out = Map.of(r.args);
  var type = '';
  for (final e in r.headers.entries) {
    if (e.key.toLowerCase() == 'content-type') type = e.value.toLowerCase();
  }
  if (r.body.isNotEmpty &&
      !type.startsWith('application/x-www-form-urlencoded')) {
    out['plain'] = r.body;
  }
  return out;
}

NativeFn _wsGet(
  CType Function(Types t) type,
  Object? Function(_WebServerModel w) f,
) => NativeFn((c) {
  final self = c.selfEv;
  return Bound(type(c.t), (s) => f(_ws(self(s))));
});

NativeFn _byIndex(
  CType Function(Types t) type,
  Object? Function(_WebServerModel w, int i) f,
) => NativeFn((c) {
  c.need(1);
  final self = c.selfEv;
  final i = c.int_(0);
  return Bound(type(c.t), (s) => f(_ws(self(s)), i(s) as int));
});

/// `send` and `send_P`: a status, then optionally a type and a body.
NativeFn _send() => NativeFn((c) {
  c.need(1, 4);
  final self = c.selfEv;
  final code = c.int_(0);
  final type = c.n > 1 ? c.text(1) : (_) => 'text/html';
  final body = c.n > 2 ? c.text(2) : (_) => '';
  if (c.n == 4) c.ulong(3);
  return voidCall(c, (s) {
    final w = _ws(self(s));
    w.m.sync();
    w.respond(code(s) as int, (type(s) ?? '') as String, body(s) as String);
  });
});

NativeClass _webServerClass(String name, Board b) => NativeClass(
  name,
  construct: (c) {
    c.need(0, 2);
    final m = c.m;
    final methods = _methodsOf(b);
    final port = c.n == 0
        ? (_) => 80
        : c.n == 2
        ? c.u16(1)
        : c.u16(0);
    return Bound(c.t.void_, (s) => _WebServerModel(m, port(s) as int, methods));
  },
  methods: {
    'begin': NativeFn((c) {
      c.need(0, 1);
      final self = c.selfEv;
      final port = c.n == 1 ? c.u16(0) : null;
      return voidCall(c, (s) {
        final w = _ws(self(s));
        if (port != null) w.port = port(s) as int;
        w.net.serverBegin(w.port);
      });
    }),
    'stop': _stop,
    'close': _stop,
    'on': NativeFn((c) {
      c.need(2, 4);
      final self = c.selfEv;
      final uri = c.text(0);
      final method = c.n >= 3 ? c.int_(1) : null;
      final fn = c.function(c.n >= 3 ? 2 : 1);
      if (c.n == 4) c.function(3);
      return voidCall(c, (s) {
        final w = _ws(self(s));
        w.routes.add(
          _Route(
            uri(s) as String,
            method?.call(s) as int? ?? w.methods.any,
            fn,
          ),
        );
      });
    }),
    'onNotFound': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final fn = c.function(0);
      return voidCall(c, (s) => _ws(self(s)).notFound = fn);
    }),
    'enableCORS': NativeFn((c) {
      c.need(0, 1);
      final self = c.selfEv;
      final on = c.n == 1 ? c.boolean(0) : (_) => 1;
      return voidCall(c, (s) => _ws(self(s)).cors = on(s) == 1);
    }),
    'enableDelay': NativeFn((c) => voidCall(c, (_) {})),
    'handleClient': NativeFn(waits: true, (c) {
      c.need(0);
      final self = c.selfEv;
      final esp32 = isEsp32Family(b);
      return voidCall(c, (s) {
        final w = _ws(self(s));
        final m = w.m;
        m.sync();
        w.finish();
        final r = w.net.serverNextRequest(w.port);
        if (r == null) {
          // The ESP32 core waits a millisecond when no client is there,
          // so an idle loop() does not spin flat out.
          if (esp32) m.startWait(DelayTask(m.now + 1000));
          return;
        }
        w
          ..current = r
          ..args = _argsOf(r)
          ..answered = false
          ..contentLength = null
          ..streaming = null
          ..headers.clear();
        final method = w.methods.byName[r.method];
        for (final route in w.routes) {
          if (route.uri != r.path) continue;
          if (route.method != w.methods.any && route.method != method) {
            continue;
          }
          m.callUser(route.fn, const []);
          return;
        }
        final nf = w.notFound;
        if (nf != null) {
          m.callUser(nf, const []);
          return;
        }
        w.respond(404, 'text/html', 'Not found: ${r.path}');
      });
    }),
    'send': _send(),
    'send_P': _send(),
    'sendHeader': NativeFn((c) {
      c.need(2, 3);
      final self = c.selfEv;
      final k = c.text(0), v = c.text(1);
      return voidCall(
        c,
        (s) => _ws(self(s)).headers[k(s) as String] = v(s) as String,
      );
    }),
    'setContentLength': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final n = c.ulong(0);
      return voidCall(c, (s) => _ws(self(s)).contentLength = n(s) as int);
    }),
    'sendContent': _sendContent,
    'sendContent_P': _sendContent,
    'arg': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      if (c.isText(0) && c.type(0) is! IntType) {
        final name = c.text(0);
        return Bound(c.t.string, (s) => _ws(self(s)).args[name(s)] ?? '');
      }
      final i = c.int_(0);
      return Bound(c.t.string, (s) {
        final vs = _ws(self(s)).args.values.toList();
        final k = i(s) as int;
        return k >= 0 && k < vs.length ? vs[k] : '';
      });
    }),
    'argName': _byIndex((t) => t.string, (w, i) {
      final ks = w.args.keys.toList();
      return i >= 0 && i < ks.length ? ks[i] : '';
    }),
    'args': _wsGet((t) => t.int_, (w) => w.args.length),
    'hasArg': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final name = c.text(0);
      return Bound(
        c.t.bool_,
        (s) => _ws(self(s)).args.containsKey(name(s)) ? 1 : 0,
      );
    }),
    'uri': _wsGet((t) => t.string, (w) => w.uri),
    'method': _wsGet(
      (t) => t.int_,
      (w) => w.methods.byName[w.current?.method] ?? w.methods.any,
    ),
    'header': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      if (c.isText(0) && c.type(0) is! IntType) {
        final name = c.text(0);
        return Bound(
          c.t.string,
          (s) => _ws(self(s)).header(name(s) as String) ?? '',
        );
      }
      final i = c.int_(0);
      return Bound(c.t.string, (s) {
        final vs = _ws(self(s)).current?.headers.values.toList() ?? const [];
        final k = i(s) as int;
        return k >= 0 && k < vs.length ? vs[k] : '';
      });
    }),
    'headerName': _byIndex((t) => t.string, (w, i) {
      final ks = w.current?.headers.keys.toList() ?? const [];
      return i >= 0 && i < ks.length ? ks[i] : '';
    }),
    'headers': _wsGet((t) => t.int_, (w) => w.current?.headers.length ?? 0),
    'hasHeader': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final name = c.text(0);
      return Bound(
        c.t.bool_,
        (s) => _ws(self(s)).header(name(s) as String) == null ? 0 : 1,
      );
    }),
    'hostHeader': _wsGet((t) => t.string, (w) => w.header('Host') ?? ''),
    'collectHeaders': NativeFn((c) => voidCall(c, (_) {})),
    'collectAllHeaders': NativeFn((c) => voidCall(c, (_) {})),
    'client': NativeFn((c) {
      final self = c.selfEv;
      return Bound(wifiClientClass.type, (s) {
        final w = _ws(self(s));
        return WifiClientModel(w.m)..remote = w.current?.client ?? '0.0.0.0';
      });
    }),
  },
);

final _stop = NativeFn((c) {
  final self = c.selfEv;
  return voidCall(c, (s) {
    final w = _ws(self(s));
    w.net.serverStop(w.port);
  });
});

final _sendContent = NativeFn((c) {
  c.need(1, 2);
  final self = c.selfEv;
  final text = c.text(0);
  if (c.n == 2) c.ulong(1);
  return voidCall(c, (s) => _ws(self(s)).content(text(s) as String));
});

Map<String, String> _methodMacros(Board b) {
  final m = _methodsOf(b);
  return {
    for (final e in m.byName.entries) 'HTTP_${e.key}': '${e.value}',
    'HTTP_ANY': '${m.any}',
    'CONTENT_LENGTH_UNKNOWN': '((size_t)-1)',
    'CONTENT_LENGTH_NOT_SET': '((size_t)-2)',
  };
}

/// The web server libraries for [b], with the WiFi classes their sketches
/// also use.
List<Library> webServerLibraries(Board b) {
  final esp8266 = b.id == 'esp8266' || b.id == 'd1_mini';
  final cls = _webServerClass(esp8266 ? 'ESP8266WebServer' : 'WebServer', b);
  return [
    Library(
      name: esp8266 ? 'ESP8266WebServer' : 'WebServer',
      headers: [if (esp8266) 'ESP8266WebServer.h' else 'WebServer.h'],
      macros: {...wifiMacros, ..._methodMacros(b)},
      classes: [cls, wifiClass, wifiClientClass, ipClass],
      objects: {'WiFi': ('WiFiClass', (m) => WifiModel(m))},
    ),
  ];
}
