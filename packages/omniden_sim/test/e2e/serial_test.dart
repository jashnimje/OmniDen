import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  test('16-bit int overflow prints -25536, as on a real Uno', () {
    final sim = simulate('int_overflow', bareUno);
    sim.runFor(const Duration(milliseconds: 100));
    expect(sim.serialText.split(RegExp(r'\r?\n')).where((l) => l.isNotEmpty), [
      '-25536',
      '-25536',
    ]);
  });

  test('Serial prints, then echoes input in capitals', () {
    final sim = simulate('serial_echo', bareUno);
    sim.runFor(const Duration(milliseconds: 100));
    expect(sim.serialText, 'hello from the uno\r\n');
    sim.writeSerial('omni');
    sim.runFor(const Duration(milliseconds: 50));
    expect(sim.serialText, 'hello from the uno\r\nOMNI');
  });
}
