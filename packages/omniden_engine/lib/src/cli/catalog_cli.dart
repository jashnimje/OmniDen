import 'dart:convert';

import 'package:args/args.dart';
import 'package:args/command_runner.dart';

import 'api_verb.dart';
import 'omni_command_runner.dart';
import 'one_shot.dart';

typedef _Build = Map<String, Object?> Function(ArgResults a);

const _json = JsonEncoder.withIndent('  ');

/// One `omni catalog` verb: builds the command's args, sends it, prints
/// the reply.
class _Verb extends Command<int> with SendsApiCommand {
  _Verb(
    this.name,
    this.description,
    this.apiCommand,
    this._build, {
    this.usageLine = '',
    void Function(ArgParser)? options,
  }) {
    options?.call(argParser);
  }

  @override
  final String name;
  @override
  final String description;
  @override
  final String apiCommand;
  final _Build _build;
  final String usageLine;

  @override
  String get invocation =>
      '${super.invocation.replaceFirst(' [arguments]', '')} $usageLine'
          .trimRight();

  @override
  Future<int> run() async {
    final args = _build(argResults!);
    final omni = runner! as OmniCommandRunner;
    final engine = await omni.connect();
    try {
      final result = await engine.handle(apiCommand, args);
      omni.out.writeln(_json.convert(result));
      return result['ok'] == true ? 0 : 1;
    } finally {
      await closeOneShot(engine);
    }
  }
}

class _Group extends Command<int> {
  _Group(this.name, this.description, List<Command<int>> verbs) {
    verbs.forEach(addSubcommand);
  }

  @override
  final String name;
  @override
  final String description;
}

String _one(ArgResults a, String what) {
  if (a.rest.length != 1) throw UsageException('needs $what', '');
  return a.rest.single;
}

/// `omni catalog`: the board catalogue, read from boards/.
Command<int> catalogCommand() => _Group(
  'catalog',
  'The board catalogue: every board Omni Den knows, one board in full, and '
      'what a board or one of its pins can do.',
  [
    _Verb(
      'list',
      'Every board, with its chip, capabilities, simulator paths and whether '
          'the Omni Den firmware runs on it: omni catalog list --family esp32.',
      'catalog.list',
      (a) => {
        'family': ?a.option('family'),
        if (a.flag('simulate')) 'simulate': true,
        if (a.flag('firmware')) 'firmware': true,
      },
      options: (p) => p
        ..addOption(
          'family',
          help: 'Only one chip family: avr, esp32, esp8266, rp2, stm32...',
        )
        ..addFlag(
          'simulate',
          negatable: false,
          help: 'Only the boards the simulator runs.',
        )
        ..addFlag(
          'firmware',
          negatable: false,
          help: 'Only the boards the Omni Den firmware runs on.',
        ),
    ),
    _Verb(
      'board',
      'One board in full, by its id or an alias: its pins and what each can '
          'do, its buses, headers, builds and flashers: omni catalog board '
          'esp32s3.',
      'catalog.board',
      (a) => {'id': _one(a, 'a board id, such as esp32s3')},
      usageLine: 'BOARD',
    ),
    _Verb(
      'support',
      'Whether a board can do something, and why not when it cannot, with '
          'the layer that says no (board, target or this device): omni '
          'catalog support esp32 --target sim.interp pause step_instruction, '
          'omni catalog support uno flash, omni catalog support esp32s3 '
          '(every capability), omni catalog support esp32c3 --capability '
          'omni_firmware, omni catalog support esp32 --capability analog '
          '--pin 4.',
      'catalog.support',
      (a) {
        final pin = a.option('pin');
        final n = pin == null ? null : int.tryParse(pin);
        if (pin != null && n == null) {
          throw UsageException('--pin takes a GPIO number', '');
        }
        if (a.rest.isEmpty) {
          throw UsageException('needs a board id, such as esp32s3', '');
        }
        final caps = a.rest.skip(1).toList();
        if (caps.isNotEmpty && a.option('capability') != null) {
          throw UsageException(
            'name capabilities after the board or with --capability, not both',
            '',
          );
        }
        return {
          'board': a.rest.first,
          'target': ?a.option('target'),
          'capability': ?(caps.length == 1
              ? caps.single
              : a.option('capability')),
          if (caps.length > 1) 'capabilities': caps,
          'pin': ?n,
          if (a.flag('wifi-off')) 'wifi': false,
        };
      },
      usageLine: 'BOARD [CAPABILITY...]',
      options: (p) => p
        ..addOption(
          'target',
          help:
              'Where the program runs: sim.chip, sim.interp, board:PORT or '
              'probe:ID. Left out, the board and this device answer.',
        )
        ..addOption(
          'capability',
          help:
              'A maker capability (run, pause, step_instruction, flash, '
              'wifi, i2s), a board capability (timers, eeprom), '
              'omni_firmware, simulate, or with --pin a pin capability '
              '(analog, pwm).',
        )
        ..addOption('pin', help: 'A GPIO, to ask about one pin.')
        ..addFlag(
          'wifi-off',
          negatable: false,
          help: 'Ask about an analog read with Wi-Fi off.',
        ),
    ),
  ],
);
