import '../board.dart';
import '../hal.dart';
import '../natives.dart';
import '../runtime.dart';
import 'network.dart';

/// WiFiManager: join the network the board remembers, or open a setup
/// access point with a page for picking one.
///
/// In the simulator the remembered network is [SimNetwork.savedNetwork].
/// With none, or when it does not join, the portal runs as the library's
/// does: the board's own access point, and its web server on port 80 at
/// the access point's address. A phone on that access point that opens
/// `/wifisave?s=<ssid>&p=<password>` (what the portal's form sends) makes
/// the board join that network; once it joins, the portal closes and
/// autoConnect returns true. With a portal timeout set, it gives up after
/// that many seconds and returns false.

class _WifiManagerModel {
  _WifiManagerModel(this.m);
  final Machine m;
  int portalTimeoutS = 0;
  int connectTimeoutS = 30;
  bool blocking = true;
  String? apName;
  String apPassword = '';

  /// Set while the portal runs.
  _Portal? portal;

  SimNetwork get net => m.hal.network;
}

class _Portal {
  _Portal(this.startedUs);
  final int startedUs;

  /// When the network chosen in the portal started joining, or null.
  int? joiningSince;
}

_WifiManagerModel _wm(Object? o) => o as _WifiManagerModel;

const _portalPort = 80;

/// The default portal name, as the library makes it from the chip id.
String _defaultName(_WifiManagerModel w) {
  final mac = w.net.macAddress.split(':');
  final tail = mac.length >= 3 ? mac.sublist(mac.length - 3).join() : '';
  return 'ESP_${tail.toUpperCase()}';
}

void _openPortal(_WifiManagerModel w) {
  final name = w.apName ?? _defaultName(w);
  w.net.softAp(name, w.apPassword);
  w.net.serverBegin(_portalPort);
  w.portal = _Portal(w.m.hal.micros);
}

void _closePortal(_WifiManagerModel w) {
  w.net.serverStop(_portalPort);
  w.net.softApStop();
  w.portal = null;
}

/// Serves the portal's requests and checks its timeout. Returns true when
/// the board has joined, false when the portal gave up, null while it
/// runs.
bool? _portalStep(_WifiManagerModel w) {
  final p = w.portal!;
  final net = w.net;
  final now = w.m.hal.micros;
  while (true) {
    final r = net.serverNextRequest(_portalPort);
    if (r == null) break;
    if (r.path == '/wifisave' && r.args.containsKey('s')) {
      final ssid = r.args['s']!;
      net.serverRespond(
        r.id,
        200,
        'text/html',
        '<p>Credentials saved. Trying to connect to $ssid.</p>',
      );
      net.wifiBegin(ssid, r.args['p'] ?? '', now ~/ 1000);
      p.joiningSince = now;
    } else if (r.path == '/' || r.path == '/wifi') {
      net.serverRespond(r.id, 200, 'text/html', _portalPage(net));
    } else {
      net.serverRespond(
        r.id,
        302,
        'text/plain',
        '',
        headers: {'Location': 'http://${net.softApIp}/'},
      );
    }
  }
  if (p.joiningSince != null) {
    final st = net.wifiStatus(now ~/ 1000);
    if (st == WifiStatus.connected) {
      _closePortal(w);
      return true;
    }
    if (st == WifiStatus.connectFailed ||
        st == WifiStatus.noSsid ||
        now - p.joiningSince! >= w.connectTimeoutS * 1000000) {
      p.joiningSince = null;
    }
  }
  if (w.portalTimeoutS > 0 &&
      p.joiningSince == null &&
      now - p.startedUs >= w.portalTimeoutS * 1000000) {
    _closePortal(w);
    return false;
  }
  return null;
}

String _portalPage(SimNetwork net) {
  final rows = [
    for (final ap in net.scan()) '<li>${ap.ssid} (${ap.rssi} dBm)</li>',
  ].join();
  return '<h1>Choose a network</h1><ul>$rows</ul>'
      '<form action="/wifisave"><input name="s"><input name="p" type="password">'
      '<button>Save</button></form>';
}

/// autoConnect or startConfigPortal: [join] first tries the remembered
/// network.
NativeFn _connect({required bool join}) => NativeFn(waits: true, (c) {
  c.need(0, 2);
  final self = c.selfEv;
  final name = c.n > 0 ? c.text(0) : null;
  final pass = c.n > 1 ? c.text(1) : null;
  return Bound(c.t.bool_, (s) {
    final w = _wm(self(s));
    final m = w.m;
    m.sync();
    if (name != null) w.apName = name(s) as String;
    w.apPassword = (pass?.call(s) ?? '') as String;
    final saved = join ? w.net.savedNetwork : null;
    final start = m.hal.micros;
    if (saved != null) w.net.wifiBegin(saved.$1, saved.$2, start ~/ 1000);
    var joining = saved != null;
    m.startWait(
      PollTask(m, 50000, (task) {
        final now = m.hal.micros;
        if (joining) {
          final st = w.net.wifiStatus(now ~/ 1000);
          if (st == WifiStatus.connected) {
            task.result = 1;
            return true;
          }
          if (st == WifiStatus.disconnected &&
              now - start < w.connectTimeoutS * 1000000) {
            return false;
          }
          joining = false;
        }
        if (w.portal == null) {
          _openPortal(w);
          if (!w.blocking) {
            task.result = 0;
            return true;
          }
        }
        final done = _portalStep(w);
        if (done == null) return false;
        task.result = done ? 1 : 0;
        return true;
      })..wakeAt = m.hal.micros,
    );
    return null;
  });
});

NativeFn _setSeconds(void Function(_WifiManagerModel w, int v) set) =>
    NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final v = c.ulong(0);
      return voidCall(c, (s) => set(_wm(self(s)), v(s) as int));
    });

NativeFn _ignored() => NativeFn((c) => voidCall(c, (_) {}));

final _wifiManagerClass = NativeClass(
  'WiFiManager',
  construct: (c) {
    final m = c.m;
    return Bound(c.t.void_, (_) => _WifiManagerModel(m));
  },
  methods: {
    'autoConnect': _connect(join: true),
    'startConfigPortal': _connect(join: false),
    'setConfigPortalTimeout': _setSeconds((w, v) => w.portalTimeoutS = v),
    'setTimeout': _setSeconds((w, v) => w.portalTimeoutS = v),
    'setConnectTimeout': _setSeconds((w, v) => w.connectTimeoutS = v),
    'setConfigPortalBlocking': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final v = c.boolean(0);
      return voidCall(c, (s) => _wm(self(s)).blocking = v(s) == 1);
    }),
    'process': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.bool_, (s) {
        final w = _wm(self(s));
        w.m.sync();
        if (w.portal == null) return 0;
        return _portalStep(w) == true ? 1 : 0;
      });
    }),
    'resetSettings': NativeFn((c) {
      final self = c.selfEv;
      return voidCall(c, (s) {
        final w = _wm(self(s));
        w.net.forgetSavedNetwork();
        w.net.wifiDisconnect();
      });
    }),
    'getWiFiSSID': NativeFn((c) {
      c.need(0, 1);
      final self = c.selfEv;
      return Bound(c.t.string, (s) => _wm(self(s)).net.savedNetwork?.$1 ?? '');
    }),
    'getWiFiPass': NativeFn((c) {
      c.need(0, 1);
      final self = c.selfEv;
      return Bound(c.t.string, (s) => _wm(self(s)).net.savedNetwork?.$2 ?? '');
    }),
    'getConfigPortalSSID': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.string, (s) {
        final w = _wm(self(s));
        return w.apName ?? _defaultName(w);
      });
    }),
    'getConfigPortalActive': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.bool_, (s) => _wm(self(s)).portal == null ? 0 : 1);
    }),
    'stopConfigPortal': NativeFn((c) {
      final self = c.selfEv;
      return Bound(c.t.bool_, (s) {
        final w = _wm(self(s));
        if (w.portal == null) return 0;
        _closePortal(w);
        return 1;
      });
    }),
    'setDebugOutput': _ignored(),
    'setHostname': NativeFn((c) => Bound(c.t.bool_, (_) => 1)),
    'setMinimumSignalQuality': _ignored(),
    'setRemoveDuplicateAPs': _ignored(),
    'setTitle': _ignored(),
    'setClass': _ignored(),
    'setDarkMode': _ignored(),
    'setConnectRetries': _ignored(),
    'setBreakAfterConfig': _ignored(),
    'setCaptivePortalEnable': _ignored(),
    'setWiFiAutoReconnect': _ignored(),
  },
);

Library wifiManagerLibrary(Board b) => Library(
  name: 'WiFiManager',
  headers: const ['WiFiManager.h'],
  macros: wifiMacros,
  classes: [_wifiManagerClass, wifiClass, wifiClientClass, ipClass],
  objects: {'WiFi': ('WiFiClass', (m) => WifiModel(m))},
);
