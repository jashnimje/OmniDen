/// The electrical model of a running circuit: nets, the sources that drive
/// them, the elements between them, and the DC solve that gives every net
/// its voltage and every element its current.
///
/// Nets that touch only digital pins resolve in one step. Nets joined by
/// resistors, LEDs, knobs and switches form a group, and a group is solved
/// by nodal analysis: each source is a voltage behind its resistance, each
/// LED or diode a piecewise-linear diode (a forward voltage plus a series
/// resistance, open below it). A group is solved again only when one of its
/// sources or elements changes, and a solve already seen is reused.
library;

import 'dart:math' as math;

import '../boards/boards.dart';

/// Conductance from every unknown net to ground, so a net with nothing on
/// it still solves. 1e-12 S is a 1 TOhm leak.
const double _gmin = 1e-12;

/// Below this conductance an element does not count as a path when deciding
/// whether a net floats: 10 MOhm.
const double _pathConductance = 1e-7;

/// One electrical node.
class Net {
  Net(this.index, this.name, {this.rail, this.railVolts = 0})
    : voltage = railVolts,
      floating = rail == null,
      level = rail == null ? null : railVolts > 1.0;

  final int index;
  final String name;

  /// Set when this net is a supply rail with a fixed voltage.
  final Rail? rail;
  final double railVolts;

  /// What is connected here, as "board.D9" or "led1.anode", for messages.
  final List<String> terminals = [];
  final List<Driver> drivers = [];
  final List<Element> elements = [];

  /// The input thresholds of the board, applied to every reader of this net.
  double lowBelow = 1.5;
  double highAbove = 3.0;

  Group? group;

  double voltage;

  /// True when nothing drives this net: no source, no path to a rail.
  bool floating;

  /// The logic level a digital input reads, or null when floating.
  bool? level;

  final List<void Function(Net net)> _listeners = [];

  bool get isRail => rail != null;

  /// Calls [listener] whenever [level] changes, floating included.
  void listen(void Function(Net net) listener) => _listeners.add(listener);

  void _notify() {
    for (final l in List.of(_listeners)) {
      l(this);
    }
  }

  @override
  String toString() => 'Net($name ${voltage.toStringAsFixed(3)} V)';
}

/// What a source on a net is doing.
enum Drive {
  /// An input with nothing enabled: high impedance.
  floating,
  high,
  low,
  pullUp,
  pullDown,
}

/// A source on one net: a voltage behind a resistance, or nothing.
///
/// A board pin is one; so is a part's output. [current] is the current it
/// pushes into the net, negative when it sinks.
class Driver {
  /// Use [Network.addDriver], which wires it into the solve.
  Driver._(this.net, this.owner, {this.ratedMilliamps, this.maxMilliamps});

  final Net net;

  /// Who owns it, as "board.D9" or "hcsr04.echo".
  final String owner;
  final double? ratedMilliamps;
  final double? maxMilliamps;

  Network? _network;

  bool active = false;
  double volts = 0;
  double ohms = 1;

  /// True for a push-pull output, false for a pull resistor.
  bool strong = false;

  /// Amps into the net, after the last solve.
  double current = 0;

  /// Drives [volts] behind [ohms].
  void set(double volts, double ohms, {bool strong = true}) {
    if (active &&
        this.volts == volts &&
        this.ohms == ohms &&
        this.strong == strong) {
      return;
    }
    active = true;
    this.volts = volts;
    this.ohms = ohms;
    this.strong = strong;
    _network?._touchNet(net);
  }

  /// Lets go of the net.
  void release() {
    if (!active) return;
    active = false;
    strong = false;
    _network?._touchNet(net);
  }
}

/// Builds the equations for one group.
class Stamp {
  Stamp._(this._size)
    : matrix = List.generate(_size, (_) => List.filled(_size, 0.0)),
      rhs = List.filled(_size, 0.0);

  final int _size;
  final List<List<double>> matrix;
  final List<double> rhs;
  late Map<Net, int> _index;

  int _of(Net n) => n.isRail ? -1 : (_index[n] ?? -1);

  /// A conductance [g] siemens between [a] and [b].
  void conductance(Net a, Net b, double g) {
    final i = _of(a), j = _of(b);
    if (i >= 0) matrix[i][i] += g;
    if (j >= 0) matrix[j][j] += g;
    if (i >= 0 && j >= 0) {
      matrix[i][j] -= g;
      matrix[j][i] -= g;
    }
    if (i >= 0 && j < 0) rhs[i] += g * _known(b);
    if (j >= 0 && i < 0) rhs[j] += g * _known(a);
  }

  /// A current of [amps] pushed into [net] from outside.
  void inject(Net net, double amps) {
    final i = _of(net);
    if (i >= 0) rhs[i] += amps;
  }

  /// A voltage [volts] behind [ohms] to ground at [net].
  void source(Net net, double volts, double ohms) {
    final i = _of(net);
    if (i < 0) return;
    final g = 1 / ohms;
    matrix[i][i] += g;
    rhs[i] += g * volts;
  }

  /// A current [gm] times the voltage from [cp] to [cn], flowing out of
  /// [from] and into [to]: a transistor's collector current controlled by
  /// its base.
  void transconductance(Net from, Net to, Net cp, Net cn, double gm) {
    void add(Net row, double sign) {
      final i = _of(row);
      if (i < 0) return;
      for (final (col, k) in [(cp, gm), (cn, -gm)]) {
        final j = _of(col);
        if (j >= 0) {
          matrix[i][j] += sign * k;
        } else {
          rhs[i] -= sign * k * _known(col);
        }
      }
    }

    add(from, 1);
    add(to, -1);
  }

  double _known(Net n) => n.isRail ? n.railVolts : 0;

  int get size => _size;
}

/// A two-terminal (or more) part of the circuit the solver includes.
abstract class Element {
  Element(this.owner);

  /// The part id it belongs to.
  final String owner;
  Network? _network;

  List<Net> get nets;

  void stamp(Stamp s);

  /// After a solve: updates a nonlinear state from the voltages. Returns
  /// true when it changed, so the group is solved again.
  bool settle() => false;

  /// Works out [current] from the solved voltages.
  void measure();

  /// The amps through the element after the last solve, in its own
  /// direction (a to b, anode to cathode).
  double current = 0;

  /// The conductance between [a] and [b] through this element, for the
  /// floating check.
  double pathConductance(Net a, Net b);

  /// What changes this element's equations, for reusing a solve.
  void signature(StringBuffer out);

  /// The nonlinear state, saved with a reused solve: a diode's on or off,
  /// a transistor's mode.
  Object? get state => null;
  set state(Object? value) {}

  void changed() => _network?._touchElement(this);
}

class Resistor extends Element {
  Resistor(super.owner, this.a, this.b, double ohms) : _ohms = ohms;

  final Net a, b;
  double _ohms;

  double get ohms => _ohms;
  set ohms(double v) {
    if (v == _ohms) return;
    _ohms = v;
    changed();
  }

  @override
  List<Net> get nets => [a, b];

  @override
  void stamp(Stamp s) => s.conductance(a, b, 1 / _ohms);

  @override
  void measure() => current = (a.voltage - b.voltage) / _ohms;

  @override
  double pathConductance(Net x, Net y) => 1 / _ohms;

  @override
  void signature(StringBuffer out) => out
    ..write(_ohms)
    ..write(',');
}

/// A contact: a button, a relay contact. Closed it is [closedOhms].
class Switch extends Element {
  Switch(super.owner, this.a, this.b, {this.closedOhms = 0.05});

  final Net a, b;
  final double closedOhms;
  bool _closed = false;

  bool get closed => _closed;
  set closed(bool v) {
    if (v == _closed) return;
    _closed = v;
    changed();
  }

  @override
  List<Net> get nets => [a, b];

  @override
  void stamp(Stamp s) {
    if (_closed) s.conductance(a, b, 1 / closedOhms);
  }

  @override
  void measure() =>
      current = _closed ? (a.voltage - b.voltage) / closedOhms : 0;

  @override
  double pathConductance(Net x, Net y) => _closed ? 1 / closedOhms : 0;

  @override
  void signature(StringBuffer out) => out.write(_closed ? 'c,' : 'o,');
}

/// A piecewise-linear diode: open below [forwardVolts], and above it
/// [forwardVolts] plus [seriesOhms] times the current.
class Diode extends Element {
  Diode(
    super.owner,
    this.anode,
    this.cathode, {
    required this.forwardVolts,
    required double seriesOhms,
  }) : seriesOhms = math.max(seriesOhms, 0.01);

  final Net anode, cathode;
  final double forwardVolts;
  final double seriesOhms;

  /// Reverse leakage when off: 1 GOhm.
  static const double _offConductance = 1e-9;

  bool on = false;

  @override
  List<Net> get nets => [anode, cathode];

  @override
  void stamp(Stamp s) {
    if (on) {
      final g = 1 / seriesOhms;
      s.conductance(anode, cathode, g);
      s.inject(anode, g * forwardVolts);
      s.inject(cathode, -g * forwardVolts);
    } else {
      s.conductance(anode, cathode, _offConductance);
    }
  }

  @override
  bool settle() {
    final v = anode.voltage - cathode.voltage;
    if (on && v < forwardVolts) {
      on = false;
      return true;
    }
    if (!on && v > forwardVolts + 1e-9) {
      on = true;
      return true;
    }
    return false;
  }

  @override
  void measure() {
    final v = anode.voltage - cathode.voltage;
    current = on ? math.max(0, (v - forwardVolts) / seriesOhms) : 0;
  }

  @override
  double pathConductance(Net x, Net y) => on ? 1 / seriesOhms : 0;

  @override
  void signature(StringBuffer out) {}

  @override
  Object? get state => on;

  @override
  set state(Object? value) => on = value == true;
}

/// A part's own draw from its supply, such as an LED strip's: a resistance
/// between two nets that the short check leaves alone, because a large
/// current through it is the part working, not a wire across the supply.
class Load extends Element {
  Load(super.owner, this.a, this.b, double ohms) : _ohms = ohms;

  final Net a, b;
  double _ohms;

  double get ohms => _ohms;
  set ohms(double v) {
    if (v == _ohms) return;
    _ohms = v;
    changed();
  }

  @override
  List<Net> get nets => [a, b];

  @override
  void stamp(Stamp s) => s.conductance(a, b, 1 / _ohms);

  @override
  void measure() => current = (a.voltage - b.voltage) / _ohms;

  @override
  double pathConductance(Net x, Net y) => 1 / _ohms;

  @override
  void signature(StringBuffer out) => out
    ..write(_ohms)
    ..write(',');
}

/// What an NPN transistor is doing.
enum BjtMode { cutoff, active, saturated }

/// An NPN bipolar transistor, piecewise linear like [Diode]:
///
/// - **cutoff:** the base-emitter junction is below [vbe], so no base or
///   collector current flows.
/// - **active:** the base-emitter junction is a diode of [vbe] plus
///   [baseOhms], and the collector takes [beta] times the base current,
///   whatever the collector voltage.
/// - **saturated:** the collector would need more than the load lets
///   through, so it sits [vceSat] above the emitter behind [satOhms], and
///   the collector current is what the load gives.
///
/// [current] is the collector current; [baseCurrent] the base current.
class Bjt extends Element {
  Bjt(
    super.owner,
    this.collector,
    this.base,
    this.emitter, {
    this.beta = 200,
    this.vbe = 0.65,
    this.baseOhms = 5,
    this.vceSat = 0.2,
    this.satOhms = 1,
  });

  final Net collector, base, emitter;
  final double beta;
  final double vbe;
  final double baseOhms;
  final double vceSat;
  final double satOhms;

  static const double _off = 1e-9;

  BjtMode mode = BjtMode.cutoff;

  /// Amps into the base, after the last solve.
  double baseCurrent = 0;

  double get _gb => 1 / baseOhms;

  @override
  List<Net> get nets => [collector, base, emitter];

  @override
  void stamp(Stamp s) {
    s.conductance(collector, emitter, _off);
    if (mode == BjtMode.cutoff) {
      s.conductance(base, emitter, _off);
      return;
    }
    final g = _gb;
    s.conductance(base, emitter, g);
    s.inject(base, g * vbe);
    s.inject(emitter, -g * vbe);
    if (mode == BjtMode.active) {
      // Ic = beta * g * (Vb - Ve - vbe), out of the collector into the
      // emitter.
      final gm = beta * g;
      s.transconductance(collector, emitter, base, emitter, gm);
      s.inject(collector, gm * vbe);
      s.inject(emitter, -gm * vbe);
    } else {
      final gs = 1 / satOhms;
      s.conductance(collector, emitter, gs);
      s.inject(collector, gs * vceSat);
      s.inject(emitter, -gs * vceSat);
    }
  }

  double get _ib => (base.voltage - emitter.voltage - vbe) * _gb;
  double get _vce => collector.voltage - emitter.voltage;

  @override
  bool settle() {
    final ib = _ib;
    final vbeNow = base.voltage - emitter.voltage;
    switch (mode) {
      case BjtMode.cutoff:
        if (vbeNow > vbe + 1e-9) {
          mode = BjtMode.active;
          return true;
        }
      case BjtMode.active:
        if (ib < 0) {
          mode = BjtMode.cutoff;
          return true;
        }
        if (_vce < vceSat) {
          mode = BjtMode.saturated;
          return true;
        }
      case BjtMode.saturated:
        if (ib < 0) {
          mode = BjtMode.cutoff;
          return true;
        }
        final ic = (_vce - vceSat) / satOhms;
        if (ic > beta * ib) {
          mode = BjtMode.active;
          return true;
        }
    }
    return false;
  }

  @override
  void measure() {
    switch (mode) {
      case BjtMode.cutoff:
        baseCurrent = 0;
        current = 0;
      case BjtMode.active:
        baseCurrent = math.max(0, _ib);
        current = beta * baseCurrent;
      case BjtMode.saturated:
        baseCurrent = math.max(0, _ib);
        current = (_vce - vceSat) / satOhms;
    }
  }

  @override
  double pathConductance(Net a, Net b) {
    final pair = {a, b};
    if (mode == BjtMode.cutoff) return 0;
    if (pair.contains(base) && pair.contains(emitter)) return _gb;
    if (mode == BjtMode.saturated &&
        pair.contains(collector) &&
        pair.contains(emitter)) {
      return 1 / satOhms;
    }
    return 0;
  }

  @override
  void signature(StringBuffer out) {}

  @override
  Object? get state => mode;

  @override
  set state(Object? value) => mode = value as BjtMode;
}

class _Solved {
  _Solved(this.voltages, this.states);
  final List<double> voltages;
  final List<Object?> states;
}

/// A set of nets joined by elements, solved together.
class Group {
  Group(this.id);

  final int id;
  final List<Net> nets = [];
  final List<Element> elements = [];
  final List<Driver> drivers = [];
  final Map<String, _Solved> _cache = {};
  bool _dirty = true;

  /// Called after every solve of this group.
  final List<void Function(Group group)> _solved = [];

  void onSolved(void Function(Group group) listener) => _solved.add(listener);

  /// True when the group is one net with nothing nonlinear or resistive
  /// in it: the digital case.
  bool get isDigital => nets.length == 1 && elements.isEmpty;
}

/// Every net of a circuit and the solve over them.
class Network {
  final List<Net> nets = [];
  final List<Group> groups = [];

  /// Elements whose two ends are both rails: their current is fixed by the
  /// rails and needs no solve.
  final List<Element> railElements = [];
  final List<Driver> _railDrivers = [];

  bool _built = false;
  bool _updating = false;
  int _batch = 0;
  final List<Group> _queue = [];
  final List<Net> _changedLevels = [];

  /// Called after each group solve, for the electrical checks.
  void Function(Group group)? onGroupSolved;

  /// Called after a driver on a rail net changes, for the checks.
  void Function(Driver driver)? onRailDriver;

  /// Called after an element between two rails changes, for the checks.
  void Function(Element element)? onRailElement;

  int solves = 0;
  int reused = 0;

  Net addNet(String name, {Rail? rail, double railVolts = 0}) {
    assert(!_built);
    final net = Net(nets.length, name, rail: rail, railVolts: railVolts);
    nets.add(net);
    return net;
  }

  /// A source on [net], released until it is set.
  Driver addDriver(
    Net net,
    String owner, {
    double? ratedMilliamps,
    double? maxMilliamps,
  }) {
    assert(!_built, 'drivers are added before build()');
    final d = Driver._(
      net,
      owner,
      ratedMilliamps: ratedMilliamps,
      maxMilliamps: maxMilliamps,
    );
    d._network = this;
    net.drivers.add(d);
    return d;
  }

  T addElement<T extends Element>(T element) {
    assert(!_built, 'elements are added before build()');
    element._network = this;
    for (final n in element.nets) {
      n.elements.add(element);
    }
    return element;
  }

  /// Groups the nets and solves every group once.
  void build() {
    final parent = List<int>.generate(nets.length, (i) => i);
    int find(int i) {
      while (parent[i] != i) {
        parent[i] = parent[parent[i]];
        i = parent[i];
      }
      return i;
    }

    final elements = <Element>{for (final n in nets) ...n.elements};
    for (final e in elements) {
      final inner = e.nets.where((n) => !n.isRail).toList();
      for (var i = 1; i < inner.length; i++) {
        parent[find(inner[i].index)] = find(inner[0].index);
      }
    }
    final byRoot = <int, Group>{};
    for (final n in nets) {
      if (n.isRail) {
        _railDrivers.addAll(n.drivers);
        continue;
      }
      final g = byRoot.putIfAbsent(find(n.index), () {
        final group = Group(groups.length);
        groups.add(group);
        return group;
      });
      g.nets.add(n);
      g.drivers.addAll(n.drivers);
      n.group = g;
    }
    for (final e in elements) {
      final inner = e.nets.where((n) => !n.isRail);
      if (inner.isEmpty) {
        railElements.add(e);
      } else {
        inner.first.group!.elements.add(e);
      }
    }
    _built = true;
    for (final e in railElements) {
      _measureRailElement(e);
    }
    batch(() {
      _queue.addAll(groups);
      for (final d in _railDrivers) {
        _measureRailDriver(d);
      }
    });
  }

  /// Runs [body] and solves what it changed once, at the end.
  void batch(void Function() body) {
    _batch++;
    try {
      body();
    } finally {
      _batch--;
    }
    _update();
  }

  void _touchNet(Net net) {
    if (!_built) return;
    final g = net.group;
    if (g == null) {
      for (final d in net.drivers) {
        _measureRailDriver(d);
      }
      return;
    }
    _queueGroup(g);
  }

  void _touchElement(Element e) {
    if (!_built) return;
    final inner = e.nets.where((n) => !n.isRail);
    if (inner.isEmpty) {
      _measureRailElement(e);
      onRailElement?.call(e);
      return;
    }
    _queueGroup(inner.first.group!);
  }

  /// An element with both ends on rails is in no group, so nothing else
  /// settles it: a diode across the supply would stay off and read 0 mA.
  void _measureRailElement(Element e) {
    for (var i = 0; i < 4 && e.settle(); i++) {}
    e.measure();
  }

  void _queueGroup(Group g) {
    if (!g._dirty) {
      g._dirty = true;
      _queue.add(g);
    }
    _update();
  }

  void _measureRailDriver(Driver d) {
    d.current = d.active ? (d.volts - d.net.railVolts) / d.ohms : 0;
    onRailDriver?.call(d);
  }

  void _update() {
    if (_updating || _batch > 0) return;
    _updating = true;
    try {
      while (_queue.isNotEmpty) {
        final g = _queue.removeAt(0);
        if (!g._dirty) continue;
        g._dirty = false;
        _solve(g);
        onGroupSolved?.call(g);
        for (final l in g._solved) {
          l(g);
        }
        final changed = List.of(_changedLevels);
        _changedLevels.clear();
        for (final n in changed) {
          n._notify();
        }
      }
    } finally {
      _updating = false;
    }
  }

  void _solve(Group g) {
    solves++;
    if (g.isDigital) {
      _solveDigital(g.nets.single);
    } else {
      _solveGroup(g);
    }
    for (final d in g.drivers) {
      d.current = d.active ? (d.volts - d.net.voltage) / d.ohms : 0;
    }
    for (final e in g.elements) {
      e.measure();
    }
    _markFloating(g);
    for (final n in g.nets) {
      _setLevel(n);
    }
  }

  void _solveDigital(Net net) {
    var g = _gmin, i = 0.0;
    for (final d in net.drivers) {
      if (!d.active) continue;
      g += 1 / d.ohms;
      i += d.volts / d.ohms;
    }
    net.voltage = i / g;
  }

  void _solveGroup(Group g) {
    final key = StringBuffer();
    for (final d in g.drivers) {
      if (d.active) {
        key
          ..write(d.volts)
          ..write('/')
          ..write(d.ohms)
          ..write(',');
      } else {
        key.write('-,');
      }
    }
    for (final e in g.elements) {
      e.signature(key);
    }
    final k = key.toString();
    final hit = g._cache[k];
    if (hit != null) {
      reused++;
      for (var i = 0; i < g.nets.length; i++) {
        g.nets[i].voltage = hit.voltages[i];
      }
      for (var i = 0; i < g.elements.length; i++) {
        g.elements[i].state = hit.states[i];
      }
      return;
    }
    for (var iteration = 0; iteration < 40; iteration++) {
      _linearSolve(g);
      var changed = false;
      for (final e in g.elements) {
        if (e.settle()) changed = true;
      }
      if (!changed) break;
    }
    if (g._cache.length > 64) g._cache.clear();
    g._cache[k] = _Solved(
      [for (final n in g.nets) n.voltage],
      [for (final e in g.elements) e.state],
    );
  }

  void _linearSolve(Group g) {
    final n = g.nets.length;
    final s = Stamp._(n);
    s._index = {for (var i = 0; i < n; i++) g.nets[i]: i};
    for (var i = 0; i < n; i++) {
      s.matrix[i][i] += _gmin;
    }
    for (final d in g.drivers) {
      if (d.active) s.source(d.net, d.volts, d.ohms);
    }
    for (final e in g.elements) {
      e.stamp(s);
    }
    final v = solveLinear(s.matrix, s.rhs);
    for (var i = 0; i < n; i++) {
      g.nets[i].voltage = v[i];
    }
  }

  void _markFloating(Group g) {
    final reached = <Net>{};
    final todo = <Net>[];
    for (final n in g.nets) {
      if (n.drivers.any((d) => d.active)) {
        reached.add(n);
        todo.add(n);
      }
      for (final e in n.elements) {
        for (final other in e.nets) {
          if (other.isRail && e.pathConductance(n, other) > _pathConductance) {
            if (reached.add(n)) todo.add(n);
          }
        }
      }
    }
    while (todo.isNotEmpty) {
      final n = todo.removeLast();
      for (final e in n.elements) {
        for (final other in e.nets) {
          if (other.isRail || other == n) continue;
          if (e.pathConductance(n, other) > _pathConductance &&
              reached.add(other)) {
            todo.add(other);
          }
        }
      }
    }
    for (final n in g.nets) {
      n.floating = !reached.contains(n);
    }
  }

  void _setLevel(Net n) {
    final bool? next;
    if (n.floating) {
      next = null;
    } else if (n.voltage <= n.lowBelow) {
      next = false;
    } else if (n.voltage >= n.highAbove) {
      next = true;
    } else {
      next = n.level ?? (n.voltage >= (n.lowBelow + n.highAbove) / 2);
    }
    if (next != n.level) {
      n.level = next;
      _changedLevels.add(n);
    }
  }
}

/// Solves `a x = b` by Gaussian elimination with partial pivoting. A tiny
/// pivot (a singular matrix) gives 0 for that unknown.
List<double> solveLinear(List<List<double>> a, List<double> b) {
  final n = b.length;
  final m = [for (final row in a) List.of(row)];
  final x = List.of(b);
  for (var col = 0; col < n; col++) {
    var best = col;
    for (var r = col + 1; r < n; r++) {
      if (m[r][col].abs() > m[best][col].abs()) best = r;
    }
    if (best != col) {
      final t = m[col];
      m[col] = m[best];
      m[best] = t;
      final tb = x[col];
      x[col] = x[best];
      x[best] = tb;
    }
    final p = m[col][col];
    if (p.abs() < 1e-30) continue;
    for (var r = col + 1; r < n; r++) {
      final f = m[r][col] / p;
      if (f == 0) continue;
      for (var c = col; c < n; c++) {
        m[r][c] -= f * m[col][c];
      }
      x[r] -= f * x[col];
    }
  }
  final out = List.filled(n, 0.0);
  for (var r = n - 1; r >= 0; r--) {
    var sum = x[r];
    for (var c = r + 1; c < n; c++) {
      sum -= m[r][c] * out[c];
    }
    final p = m[r][r];
    out[r] = p.abs() < 1e-30 ? 0 : sum / p;
  }
  return out;
}
