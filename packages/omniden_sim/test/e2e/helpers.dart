import 'dart:io';

import 'package:omniden_sim/omniden_sim.dart';

/// The compiled fixture [name], from test/fixtures/hex.
String fixtureHex(String name) =>
    File('test/fixtures/hex/$name.hex').readAsStringSync();

/// A simulation of [circuit] (YAML) running fixture [sketch].
Simulation simulate(String sketch, String circuit) =>
    Simulation.load(circuit, hex: fixtureHex(sketch));

/// An Uno with nothing on it.
const bareUno = '''
format: 1
board: uno
parts: []
nets: []
''';
