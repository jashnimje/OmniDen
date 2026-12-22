// The scenes beyond the first set: resistor bands, the meter's probes, a
// safe build order, the mains do-nots, memory maps, a supply budget, input
// thresholds, touch, the DAC, Wi-Fi signal over distance, the settings
// pages, update slots, the GATT tree, PSRAM, and the SPI and WS2812 frames
// of a lesson's own run. Every number is the simulator's, or a datasheet
// value the lesson that places the scene cites.
part of 'scene_models.dart';

/// The scenes this part builds, by kind.
Map<String, Object?>? _moreSceneModel(
  String kind,
  LessonSceneArgs a,
  BoardSpec board, {
  String? circuit,
  Map<String, Object?>? trace,
}) => switch (kind) {
  'resistor-bands' => _resistorBands(a),
  'meter' => _meter(a),
  'build-order' => _buildOrder(a, board),
  'mains-safety' => _mainsSafety(),
  'memory-map' => _memoryMap(a, board),
  'psram-map' => _psramMap(a),
  'supply-budget' => _supplyBudget(a),
  'input-thresholds' => _inputThresholds(a, board),
  'touch' => _touch(a, board),
  'dac' => _dac(a, board),
  'rssi' => _rssi(a, circuit),
  'nvs' => _nvs(a),
  'ota' => _ota(a),
  'gatt' => _gatt(trace),
  'spi' => _spi(a, board, trace),
  'ws2812' => _ws2812(a, board, circuit, trace),
  _ => null,
};

/// [n] bytes in the unit that reads best: `512 bytes`, `2 KB`, `1.25 MB`.
String bytesText(num n) {
  final v = n.toDouble();
  if (v >= 1 << 20) return '${_trim(v / (1 << 20), 2)} MB';
  if (v >= 1024) return '${_trim(v / 1024, 2)} KB';
  return '${v.round()} bytes';
}

/// The round number just above [v] an axis ends on: 80 for 77, 90000 for
/// 83600.
double _niceTop(num v) {
  if (v <= 0) return 1;
  final step = math.pow(10, (math.log(v) / math.ln10).floor()).toDouble();
  for (final f in const [1, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10]) {
    if (f * step >= v) return f * step;
  }
  return 10 * step;
}

/// [n] with thousands marked by commas, as the lessons write big counts.
String countText(num n) {
  final s = n.round().abs().toString();
  final out = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) out.write(',');
    out.write(s[i]);
  }
  return out.toString();
}

// ------------------------------------------------------------ resistor bands

/// The resistor colour code (IEC 60062), as foundations lesson 4 tables
/// it: the digit, the multiplier's power of ten, the tolerance, and the
/// colour to draw.
const resistorColours =
    <String, ({int? digit, int? power, double? tolerance, String hex})>{
      'black': (digit: 0, power: 0, tolerance: null, hex: '#1b1b1b'),
      'brown': (digit: 1, power: 1, tolerance: 1, hex: '#7b4a26'),
      'red': (digit: 2, power: 2, tolerance: 2, hex: '#d0312d'),
      'orange': (digit: 3, power: 3, tolerance: null, hex: '#f27b1a'),
      'yellow': (digit: 4, power: 4, tolerance: null, hex: '#f5d327'),
      'green': (digit: 5, power: 5, tolerance: 0.5, hex: '#2e9e48'),
      'blue': (digit: 6, power: 6, tolerance: 0.25, hex: '#2367c7'),
      'violet': (digit: 7, power: 7, tolerance: 0.1, hex: '#8547b8'),
      'grey': (digit: 8, power: 8, tolerance: 0.05, hex: '#8a8a8a'),
      'white': (digit: 9, power: 9, tolerance: null, hex: '#f4f4f4'),
      'gold': (digit: null, power: -1, tolerance: 5, hex: '#c9a227'),
      'silver': (digit: null, power: -2, tolerance: 10, hex: '#b8bcc2'),
    };

String _colourOfDigit(int d) =>
    resistorColours.entries.firstWhere((e) => e.value.digit == d).key;

String _multiplierText(int power) => switch (power) {
  -2 => 'x 0.01',
  -1 => 'x 0.1',
  0 => 'x 1',
  1 => 'x 10',
  2 => 'x 100',
  3 => 'x 1 k',
  4 => 'x 10 k',
  5 => 'x 100 k',
  6 => 'x 1 M',
  7 => 'x 10 M',
  8 => 'x 100 M',
  _ => 'x 1 G',
};

Map<String, Object?> _resistorBands(LessonSceneArgs a) {
  final ohms = a.number('ohms', 10000);
  final five = a.text('bands', '4') == '5';
  final tolerance = a.number('tolerance', 5);
  final digits = five ? 3 : 2;
  var power = (math.log(ohms) / math.ln10).floor() - (digits - 1);
  var mantissa = (ohms / math.pow(10, power)).round();
  if (mantissa >= math.pow(10, digits)) {
    mantissa = (mantissa / 10).round();
    power++;
  }
  if (power < -2 || power > 9) {
    return {
      'problem':
          'ohms is a value the bands can show, from 0.1 Ohm to 99 G Ohm.',
      'describe': '',
    };
  }
  final tolName = resistorColours.entries
      .where((e) => e.value.tolerance == tolerance)
      .firstOrNull
      ?.key;
  if (tolName == null) {
    return {
      'problem':
          'tolerance is one a band can show: 0.05, 0.1, 0.25, 0.5, 1, '
          '2, 5 or 10 %.',
      'describe': '',
    };
  }
  final shown = mantissa * math.pow(10, power).toDouble();
  final digitText = mantissa.toString().padLeft(digits, '0');
  final multiplier = resistorColours.entries
      .firstWhere((e) => e.value.power == power)
      .key;
  final bands = [
    for (final ch in digitText.split(''))
      {
        'name': _colourOfDigit(int.parse(ch)),
        'role': 'digit',
        'means': ch,
        'hex': resistorColours[_colourOfDigit(int.parse(ch))]!.hex,
      },
    {
      'name': multiplier,
      'role': 'multiplier',
      'means': _multiplierText(power),
      'hex': resistorColours[multiplier]!.hex,
    },
    {
      'name': tolName,
      'role': 'tolerance',
      'means': '${_trim(tolerance, 2)} %',
      'hex': resistorColours[tolName]!.hex,
    },
  ];
  final names = [for (final b in bands) b['name']].join(' ');
  final low = shown * (1 - tolerance / 100),
      high = shown * (1 + tolerance / 100);
  return {
    'draw': 'bands',
    'bands': bands,
    'ohms': shown,
    'readouts': [
      _readout('Bands', names),
      _readout('Reads', ohmsText(shown)),
      _readout(
        'At ${_trim(tolerance, 2)} %',
        '${ohmsText(low)} to ${ohmsText(high)}',
      ),
    ],
    'sum':
        '${digitText.split('').join(', ')} then ${_multiplierText(power)} = '
        '${ohmsText(shown)}',
    'describe':
        'A ${five ? 5 : 4}-band ${ohmsText(shown)} resistor reads $names: '
        'the digits ${digitText.split('').join(', ')}, then '
        '${_multiplierText(power)}, then $tolName for '
        '${_trim(tolerance, 2)} %, so it can be anything from '
        '${ohmsText(low)} to ${ohmsText(high)}.'
        '${(shown - ohms).abs() > ohms * 1e-6 ? ' That is the nearest value the bands show to ${ohmsText(ohms)}.' : ''}',
  };
}

// ------------------------------------------------------------------- meter

/// What a meter on current puts in the loop: a fraction of an ohm, as
/// foundations lesson 5 says.
const meterShuntOhms = 0.1;

Map<String, Object?> _meter(LessonSceneArgs a) {
  final measure = a.text('measure', 'volts');
  final v = a.number('volts', 5);
  final ohms = a.number('ohms', 220);
  final colour = a.text('color', 'red');
  final dc = _Dc();
  final top = dc.supply('V+', v);
  final mid = dc.node('resistor -');
  final gap = dc.node('LED +');
  dc.resistor('resistor', top, mid, ohms);
  // On current the meter closes the gap it is put in; on volts and ohms
  // there is no gap.
  dc.resistor('meter', mid, gap, measure == 'amps' ? meterShuntOhms : 0.01);
  final led = dc.led('led', gap, dc.gnd, colour);
  dc.solve();
  final across = v - mid.voltage;
  final ma = led.current * 1000;
  final (dial, socket, probes, reads, power) = switch (measure) {
    'amps' => (
      'mA',
      'mA',
      'in a gap in the loop, between the resistor and the LED',
      milliamps(ma),
      true,
    ),
    'ohms' => (
      'Ohm',
      'V Ohm',
      'on the resistor\'s two legs, one leg lifted out',
      ohmsText(ohms),
      false,
    ),
    _ => (
      'V DC',
      'V Ohm',
      'one each side of the resistor, red on the 5V side',
      voltsText(across),
      true,
    ),
  };
  return {
    'draw': 'meter',
    'measure': measure,
    'power': power,
    'reading': reads,
    'dial': dial,
    'socket': socket,
    'color': colour,
    'led': power ? (ma / 20).clamp(0.0, 1.0) : 0.0,
    'readouts': [
      _readout('Dial', dial),
      _readout('Red lead', '$socket socket'),
      _readout('Power', power ? 'on' : 'off'),
      _readout('Reads', reads),
    ],
    'describe': switch (measure) {
      'amps' =>
        'To read current the meter becomes part of the loop: the red lead '
            'in the mA socket, the loop opened between the resistor and the '
            'LED and the probes in the gap. It reads ${milliamps(ma)}.',
      'ohms' =>
        'To read resistance the power is off and one leg of the resistor is '
            'lifted out, so nothing else is joined across it. The probes on '
            'its legs read ${ohmsText(ohms)}.',
      _ =>
        'To read volts the probes go one each side of the resistor with the '
            'power on, red on the side nearer 5V. Nothing is unplugged. It '
            'reads ${voltsText(across)}.',
    },
  };
}

// ---------------------------------------------------------- lists of steps

/// A safe build, in the order foundations lesson 9 gives it: whether the
/// board is plugged in at each step, and what to measure.
const buildSteps = <(String, bool)>[
  ('Unplug the board.', false),
  ('Wire the rails: 5V to the + rail and GND to the - rail.', false),
  ('Plug in and measure between the rails, with nothing else in.', true),
  ('Unplug again.', false),
  ('Put the parts in.', false),
  ('Check the wiring against the plan, hole by hole.', false),
  ('Plug in, and measure first if it does not work.', true),
];

Map<String, Object?> _buildOrder(LessonSceneArgs a, BoardSpec board) {
  final step = a.number('step', 1).round().clamp(1, buildSteps.length);
  final (_, plugged) = buildSteps[step - 1];
  final rails = voltsText(board.family.volts);
  return {
    'draw': 'list',
    'items': [
      for (final (i, (text, on)) in buildSteps.indexed)
        {
          'text': text,
          'mark': i + 1 < step
              ? 'done'
              : i + 1 == step
              ? 'now'
              : 'next',
          'note': on ? 'plugged in' : 'unplugged',
        },
    ],
    'readouts': [
      _readout('Step', '$step of ${buildSteps.length}'),
      _readout(
        'Board',
        plugged ? 'plugged in' : 'unplugged',
        tone: plugged ? 'warn' : null,
      ),
      if (step == 3) _readout('The meter reads', '$rails between the rails'),
    ],
    'describe':
        'Step $step of ${buildSteps.length}: ${buildSteps[step - 1].$1} The '
        'board is ${plugged ? 'plugged in' : 'unplugged'}.'
        '${step == 3 ? ' The meter should read about $rails between the + and - rails.' : ''}'
        ' Every change after this starts with unplugging.',
  };
}

/// The four rules of foundations lesson 8, as what not to do.
const mainsDoNots = [
  'Do not let anything touch mains before the capstone stage.',
  'Do not prove a relay build on mains. Prove it on a 12 V load.',
  'Do not build for mains without a proper enclosure, a fuse and rated wire.',
  'Do not switch a mains build on until an electrician has checked it.',
];

Map<String, Object?> _mainsSafety() => {
  'draw': 'list',
  'items': [
    for (final t in mainsDoNots) {'text': t, 'mark': 'no'},
  ],
  'readouts': const [],
  'describe': 'Four things never to do with mains: ${mainsDoNots.join(' ')}',
};

// -------------------------------------------------------------- memory maps

/// The ATmega328P's memories, from its datasheet as uno lesson 19 cites:
/// 32 KB of flash with 0.5 KB for the bootloader, 2 KB of SRAM and 1 KB of
/// EEPROM.
const unoFlash = 32768, unoBootloader = 512, unoSram = 2048, unoEeprom = 1024;

/// The ESP32 on the DevKitC's WROOM-32 module, as esp32 lesson 12 cites:
/// 4 MB of flash (what the simulator's `ESP.getFlashChipSize()` gives),
/// 520 KB of SRAM in the chip, no PSRAM, and 20 KB of flash for settings in
/// five pages of 4 KB.
const esp32Flash = 4194304, esp32Sram = 532480, esp32Nvs = 20480;
const nvsPage = 4096, nvsPages = 5, nvsEntriesPerPage = 126;

Map<String, Object?> _row(
  String name,
  num amount,
  List<Map<String, Object?>> segments, {
  String? note,
}) => {
  'name': name,
  'amount': amount,
  'text': amount == 0 ? 'none' : bytesText(amount),
  'segments': segments,
  'note': ?note,
};

Map<String, Object?> _segment(
  String label,
  num amount, {
  String? tone,
  String? text,
}) => {
  'label': label,
  'amount': amount,
  'text': text ?? bytesText(amount),
  'tone': ?tone,
};

Map<String, Object?> _memoryMap(LessonSceneArgs a, BoardSpec board) {
  final toScale = a.text('scale', 'readable') == 'to-scale';
  final List<Map<String, Object?>> rows;
  final String describe;
  if (board.family.id == 'avr-5v') {
    final globals = a.number('globals', 0).round();
    rows = [
      _row('Flash', unoFlash, [
        _segment('bootloader', unoBootloader, tone: 'muted'),
        _segment('for sketches', unoFlash - unoBootloader, tone: 'accent'),
      ], note: 'keeps the program with the power off'),
      _row('SRAM', unoSram, [
        if (globals > 0) _segment('globals', globals, tone: 'warn'),
        _segment('heap and stack', unoSram - globals, tone: 'accent'),
      ], note: 'the variables, gone at a reset'),
      _row('EEPROM', unoEeprom, [
        _segment('kept with the power off', unoEeprom, tone: 'accent'),
      ], note: 'written by the sketch, about 100 000 times a byte'),
    ];
    describe =
        'The ${board.name}\'s ATmega328P has ${bytesText(unoFlash)} of flash '
        'for the program, ${bytesText(unoBootloader)} of it the bootloader, '
        '${bytesText(unoSram)} of SRAM for the variables'
        '${globals > 0 ? ', ${countText(globals)} bytes of it globals' : ''}, '
        'and ${bytesText(unoEeprom)} of EEPROM the sketch can write and keep.'
        '${toScale ? ' Drawn to scale, the SRAM is a sixteenth of the flash.' : ''}';
  } else if (board.id == 'esp32') {
    rows = [
      _row('Flash', esp32Flash, [
        _segment('settings (NVS)', esp32Nvs, tone: 'warn'),
        _segment('programs and files', esp32Flash - esp32Nvs, tone: 'accent'),
      ], note: 'the program and the settings, kept with the power off'),
      _row('SRAM', esp32Sram, [
        _segment('in the chip', esp32Sram, tone: 'accent'),
      ], note: 'the variables, the Wi-Fi and Bluetooth software'),
      _row('PSRAM', 0, const [], note: 'none on the WROOM-32 module'),
      _row('NVS', esp32Nvs, [
        for (var i = 1; i <= nvsPages; i++)
          _segment('page $i', nvsPage, tone: 'warn'),
      ], note: 'five pages of 4 KB inside the flash'),
    ];
    describe =
        'The ESP32 keeps its program in ${bytesText(esp32Flash)} of flash, '
        'with ${bytesText(esp32Nvs)} of it set aside for settings in five '
        'pages of 4 KB. Its variables live in ${bytesText(esp32Sram)} of SRAM '
        'in the chip, and the WROOM-32 module has no PSRAM.';
  } else {
    return {
      'problem':
          'memory-map draws the Uno and the ESP32. For the S3, use '
          'psram-map.',
      'describe': '',
    };
  }
  final largest = rows.map((r) => r['amount'] as num).reduce(math.max);
  return {
    'draw': 'blocks',
    'rows': [
      for (final r in rows)
        {...r, 'width': toScale ? (r['amount'] as num) / largest : 1.0},
    ],
    'readouts': [
      for (final r in rows) _readout('${r['name']}', '${r['text']}'),
    ],
    'describe': describe,
  };
}

/// The ESP32-S3 on the N16R8 module, as esp32_s3_c3 lesson 2 cites: 512 KB
/// of SRAM in the chip, 8 MB of PSRAM, and what the simulator's
/// `ESP.getFreeHeap()` (294,912 bytes) and `ESP.getMaxAllocHeap()`
/// (110,592 bytes) give. With PSRAM on, the board's memory calls take a
/// block larger than 16 KB from PSRAM (the board settings' default).
const s3Sram = 524288, s3FreeHeap = 294912, s3LargestBlock = 110592;
const s3Psram = 8388608, psramFromBytes = 16384;

Map<String, Object?> _psramMap(LessonSceneArgs a) {
  final buffer = a.number('buffer', 153600).round();
  final psram = a.raw['psram'] == null || a.flag('psram');
  final String where;
  if (psram && buffer > psramFromBytes && buffer <= s3Psram) {
    where = 'psram';
  } else if (buffer <= s3LargestBlock) {
    where = 'internal';
  } else {
    where = 'nowhere';
  }
  final rows = [
    _row('Internal SRAM', s3Sram, [
      _segment(
        'Wi-Fi, Bluetooth and the system',
        s3Sram - s3FreeHeap,
        tone: 'muted',
      ),
      if (where == 'internal') _segment('the buffer', buffer, tone: 'warn'),
      _segment(
        'free',
        s3FreeHeap - (where == 'internal' ? buffer : 0),
        tone: 'accent',
      ),
    ], note: 'largest free block ${countText(s3LargestBlock)} bytes'),
    if (psram)
      _row('PSRAM', s3Psram, [
        if (where == 'psram') _segment('the buffer', buffer, tone: 'warn'),
        _segment(
          'free',
          s3Psram - (where == 'psram' ? buffer : 0),
          tone: 'accent',
        ),
      ], note: 'outside the chip, through the cache')
    else
      _row('PSRAM', 0, const [], note: 'turned off in the board settings'),
  ];
  final largest = rows.map((r) => r['amount'] as num).reduce(math.max);
  return {
    'draw': 'blocks',
    'rows': [
      for (final r in rows)
        {...r, 'width': math.max(0.12, (r['amount'] as num) / largest)},
    ],
    'readouts': [
      _readout('The buffer goes to', switch (where) {
        'psram' => 'PSRAM',
        'internal' => 'internal SRAM',
        _ => 'nowhere: no free block is big enough',
      }, tone: where == 'nowhere' ? 'bad' : null),
      _readout('Largest internal block', '${countText(s3LargestBlock)} bytes'),
      _readout('PSRAM', psram ? bytesText(s3Psram) : 'off'),
    ],
    'describe':
        'A buffer of ${countText(buffer)} bytes '
        '${switch (where) {
          'psram' => 'is bigger than 16 KB, so with PSRAM on it goes to the 8 MB of PSRAM and the internal SRAM stays free.',
          'internal' => 'fits in the largest free block of the internal SRAM, ${countText(s3LargestBlock)} bytes, so it goes there.',
          _ => 'fits nowhere: the internal SRAM has ${countText(s3FreeHeap)} bytes free in all but no block bigger than ${countText(s3LargestBlock)}${psram ? '' : ', and PSRAM is off'}.',
        }}',
  };
}

// ----------------------------------------------------------- supply budget

Map<String, Object?> _supplyBudget(LessonSceneArgs a) {
  final supply = a.text('supply', 'USB');
  final limit = a.number('limit_ma', 500);
  final loads = <(String, double)>[];
  for (final t in a.text('loads', 'Uno=50 servo=250').split(RegExp(r'\s+'))) {
    final eq = t.indexOf('=');
    final ma = eq <= 0 ? null : double.tryParse(t.substring(eq + 1));
    if (ma == null) {
      return {
        'problem':
            'loads names each part and its milliamps, such as '
            'Uno=50 servo=250.',
        'describe': '',
      };
    }
    loads.add((t.substring(0, eq), ma));
  }
  final count = a.number('count', 1).round();
  final parts = [
    for (final l in loads.take(loads.length - 1)) l,
    for (var i = 0; i < count; i++) loads.last,
  ];
  final total = parts.fold(0.0, (s, p) => s + p.$2);
  final over = total > limit;
  final last = loads.last.$1;
  return {
    'draw': 'blocks',
    'rows': [
      {
        'name': supply,
        'amount': math.max(total, limit),
        'text': '${_trim(total, 0)} mA at once',
        'limit': limit,
        'limitLabel': 'the supply gives ${_trim(limit, 0)} mA',
        'width': 1.0,
        'segments': [
          for (final (i, (name, ma)) in parts.indexed)
            {
              'label': name,
              'amount': ma,
              'text': '${_trim(ma, 0)} mA',
              'tone': i < loads.length - 1
                  ? 'muted'
                  : (over ? 'bad' : 'accent'),
            },
        ],
      },
    ],
    'readouts': [
      _readout(
        'All at once',
        '${_trim(total, 0)} mA',
        tone: over ? 'bad' : null,
      ),
      _readout('$supply gives', '${_trim(limit, 0)} mA'),
      _readout(
        over ? 'Over by' : 'Left',
        '${_trim((limit - total).abs(), 0)} mA',
        tone: over ? 'bad' : null,
      ),
    ],
    'sum':
        '${[for (final p in parts) _trim(p.$2, 0)].join(' + ')} = '
        '${_trim(total, 0)} mA',
    'describe':
        '${[for (final p in parts) '${p.$1} ${_trim(p.$2, 0)} mA'].join(', ')} '
        'add up to ${_trim(total, 0)} mA from a $supply supply that gives '
        '${_trim(limit, 0)} mA. '
        '${over ? 'That is ${_trim(total - limit, 0)} mA too much, so the supply sags and the board can reset. Give the ${last}s their own supply.' : 'That leaves ${_trim(limit - total, 0)} mA spare.'}',
  };
}

// --------------------------------------------------------- input thresholds

Map<String, Object?> _inputThresholds(LessonSceneArgs a, BoardSpec board) {
  final v = a.number('volts', 2.5);
  final f = board.family;
  final low = f.lowBelow, high = f.highAbove, limit = f.inputLimit;
  final reads = v > limit
      ? 'too high for the pin'
      : v < low
      ? 'LOW'
      : v > high
      ? 'HIGH'
      : 'not sure';
  final top = math.max(limit, v) * 1.05;
  return {
    'draw': 'blocks',
    'rows': [
      {
        'name': 'Input',
        'amount': top,
        'text': '${voltsText(f.volts)} logic',
        'width': 1.0,
        'segments': [
          {
            'label': 'LOW',
            'amount': low,
            'text': 'below ${voltsText(low)}',
            'tone': 'accent',
          },
          {
            'label': 'not sure',
            'amount': high - low,
            'text': '',
            'tone': 'warn',
          },
          {
            'label': 'HIGH',
            'amount': f.volts - high,
            'text': 'above ${voltsText(high)}',
            'tone': 'accent',
          },
          {
            'label': 'still safe',
            'amount': limit - f.volts,
            'text': 'to ${voltsText(limit)}',
            'tone': 'muted',
          },
          {'label': 'damage', 'amount': top - limit, 'text': '', 'tone': 'bad'},
        ],
        'marker': {'at': v, 'label': voltsText(v)},
      },
    ],
    'readouts': [
      _readout(
        'digitalRead',
        reads,
        tone: switch (reads) {
          'too high for the pin' => 'bad',
          'not sure' => 'warn',
          _ => null,
        },
      ),
      _readout('LOW below', voltsText(low)),
      _readout('HIGH above', voltsText(high)),
    ],
    'describe':
        'The ${board.name} reads anything below ${voltsText(low)} as LOW and '
        'anything above ${voltsText(high)} as HIGH. In between it may read '
        'either. ${voltsText(v)} '
        '${switch (reads) {
          'too high for the pin' => 'is above the ${voltsText(limit)} the pin takes, and can damage it.',
          'not sure' => 'is in between, so the reading can change from one read to the next.',
          _ => 'reads $reads.',
        }}',
  };
}

// --------------------------------------------------------------- the curves

Map<String, Object?> _touch(LessonSceneArgs a, BoardSpec board) {
  if (board.touchPins.isEmpty) {
    return {'problem': 'The ${board.name} has no touch pins.', 'describe': ''};
  }
  final touched = a.flag('touched');
  final percent = a.number('threshold', 67);
  final rises = board.touchRisesWithFinger;
  final base = SimBoardHal.touchReading(board, pad: true, touch: 0);
  final finger = SimBoardHal.touchReading(board, pad: true, touch: 1);
  final threshold = base * percent / 100;
  bool counts(num reading) => rises ? reading > threshold : reading < threshold;
  final points = <List<num>>[
    [0, base],
    if (touched) ...[
      [1, finger],
      [2, base],
    ],
  ];
  final seen = touched && counts(finger);
  final top = _niceTop(math.max(math.max(base, finger), threshold) * 1.1);
  return {
    'draw': 'curve',
    'x': {'from': 0, 'to': 3, 'unit': 's'},
    'y': {'from': 0, 'to': top, 'unit': ''},
    'series': [
      {'name': 'touchRead', 'points': points, 'step': true},
    ],
    'hlines': [
      {'y': base, 'label': 'nothing on it ${base.round()}', 'tone': 'muted'},
      {
        'y': threshold,
        'label': 'threshold ${threshold.round()}',
        'tone': 'warn',
      },
    ],
    'readouts': [
      _readout('Nothing on it', '${base.round()}'),
      _readout('A firm touch', '${finger.round()}'),
      _readout(
        'The sketch sees',
        touched ? (seen ? 'a touch' : 'nothing') : 'nothing',
        tone: touched && !seen ? 'warn' : null,
      ),
    ],
    'describe':
        'On the ${board.name}, touchRead gives ${base.round()} with nothing on '
        'the pad and ${finger.round()} under a firm finger: the number '
        '${rises ? 'rises' : 'falls'} with a touch. The threshold, '
        '${_trim(percent, 0)} % of the reading at start-up, is '
        '${threshold.round()}. '
        '${touched ? (seen ? 'The touch from 1 s to 2 s passes it, so the sketch sees a touch.' : 'The touch from 1 s to 2 s never passes it, so the sketch sees nothing.') : 'Nothing touches the pad, so the reading stays put.'}',
  };
}

Map<String, Object?> _dac(LessonSceneArgs a, BoardSpec board) {
  if (board.dacPins.isEmpty) {
    return {'problem': 'The ${board.name} has no DAC.', 'describe': ''};
  }
  final shape = a.text('shape', 'sine');
  final value = a.number('value', 128).round().clamp(0, 255);
  final count = a.number('points', 32).round();
  final stepMs = a.number('step_ms', 0.5);
  final vdd = board.logicVolts;
  double volts(int v) => vdd * v / 256;
  final values = switch (shape) {
    'steady' => [value],
    'triangle' => [
      for (var i = 0; i < count; i++)
        (i < count / 2 ? i * 2 * 255 / count : (count - i) * 2 * 255 / count)
            .round()
            .clamp(0, 255),
    ],
    _ => [
      for (var i = 0; i < count; i++)
        (128 + 127 * math.sin(2 * math.pi * i / count)).round(),
    ],
  };
  final cycleMs = shape == 'steady' ? 10 * stepMs : values.length * stepMs;
  final points = <List<num>>[
    for (var c = 0; c < 2; c++)
      for (final (i, v) in values.indexed)
        [(c * values.length + i) * stepMs, volts(v)],
  ];
  final step = vdd / 256;
  return {
    'draw': 'curve',
    if (shape != 'steady') 'hideControls': ['value'],
    'x': {'from': 0, 'to': 2 * cycleMs, 'unit': 'ms'},
    'y': {'from': 0, 'to': vdd, 'unit': 'V'},
    'series': [
      {'name': 'GPIO ${board.dacPins.first}', 'points': points, 'step': true},
    ],
    'hlines': const [],
    'readouts': [
      _readout('One step', '${(step * 1000).toStringAsFixed(1)} mV'),
      if (shape == 'steady')
        _readout('dacWrite($value)', voltsText(volts(value)))
      else ...[
        _readout(
          'One cycle',
          '${values.length} values, ${timeText(cycleMs / 1000)}',
        ),
        _readout('Frequency', '${_trim(1000 / cycleMs, 1)} Hz'),
      ],
    ],
    'sum': shape == 'steady'
        ? 'V = ${voltsText(vdd)} x $value / 256 = ${voltsText(volts(value))}'
        : null,
    'describe': shape == 'steady'
        ? 'dacWrite with $value holds the pin at ${voltsText(volts(value))}, '
              '${voltsText(vdd)} x $value / 256, a steady level that stays put.'
        : 'A $shape of ${values.length} DAC values, one every '
              '${timeText(stepMs / 1000)}, makes one cycle in '
              '${timeText(cycleMs / 1000)}, ${_trim(1000 / cycleMs, 1)} Hz. '
              'Each value is a step of ${(step * 1000).toStringAsFixed(1)} mV, '
              'so the wave is a staircase.',
  };
}

/// The words esp32 lesson 6 gives a signal.
String signalWord(num dbm) => dbm >= -50
    ? 'excellent'
    : dbm >= -60
    ? 'good'
    : dbm >= -70
    ? 'fair'
    : dbm >= -80
    ? 'weak'
    : 'about to drop';

Map<String, Object?> _rssi(LessonSceneArgs a, String? circuit) {
  final atM = a.number('at_m', 2);
  final metres = a.number('metres', 10);
  var near = -55;
  final wifi = circuit == null
      ? null
      : loadCircuit(circuit).circuit?.network?.wifi;
  if (wifi != null && wifi.isNotEmpty) near = wifi.first.rssi;
  // In open air the signal falls 6 dB each time the distance doubles:
  // 20 x log10 of the distance ratio.
  double at(num m) => near - 20 * math.log(m / atM) / math.ln10;
  final points = <List<num>>[
    for (var i = 0; i <= 60; i++)
      () {
        final m = 0.5 * math.pow(200, i / 60);
        return [m, at(m)];
      }(),
  ];
  final here = at(metres);
  return {
    'draw': 'curve',
    'x': {'from': 0.5, 'to': 100, 'unit': 'm', 'log': true},
    'y': {'from': -100, 'to': -20, 'unit': 'dBm'},
    'series': [
      {'name': 'signal', 'points': points},
    ],
    'hlines': [
      for (final (y, w) in const [
        (-50, 'excellent'),
        (-60, 'good'),
        (-70, 'fair'),
        (-80, 'drops below'),
      ])
        {'y': y, 'label': '$y $w', 'tone': y == -80 ? 'bad' : 'muted'},
    ],
    'marker': {'x': metres, 'y': here, 'label': '${here.round()} dBm'},
    'readouts': [
      _readout(
        'At ${_trim(metres, 1)} m',
        '${here.round()} dBm, ${signalWord(here)}',
        tone: here < -80 ? 'bad' : (here < -70 ? 'warn' : null),
      ),
      _readout('At ${_trim(atM, 1)} m', '$near dBm'),
      _readout('Each doubling', '6 dB less'),
    ],
    'describe':
        'The board reads $near dBm at ${_trim(atM, 1)} m from the router. In '
        'open air the signal falls 6 dB each time the distance doubles, so at '
        '${_trim(metres, 1)} m it is about ${here.round()} dBm, '
        '${signalWord(here)}. Walls take more.',
  };
}

// --------------------------------------------------- settings and updates

Map<String, Object?> _nvs(LessonSceneArgs a) {
  final writes = a.number('writes', 630).round().clamp(0, 1 << 30);
  const round = nvsPages * nvsEntriesPerPage;
  final rows = <Map<String, Object?>>[];
  final active = writes == 0
      ? -1
      : ((writes - 1) ~/ nvsEntriesPerPage) % nvsPages;
  var mostErased = 0;
  for (var p = 0; p < nvsPages; p++) {
    final first = p * nvsEntriesPerPage;
    var erases = 0;
    var latest = writes > first ? first : -1;
    while (latest >= 0 && latest + round < writes) {
      latest += round;
      erases++;
    }
    final used = latest < 0 ? 0 : math.min(nvsEntriesPerPage, writes - latest);
    mostErased = math.max(mostErased, erases);
    rows.add({
      'name': 'Page ${p + 1}',
      'amount': nvsEntriesPerPage,
      'text': '$used of $nvsEntriesPerPage',
      'width': 1.0,
      'segments': [
        if (used > 0)
          {
            'label': p == active ? 'being written' : 'used up',
            'amount': used,
            'text': '$used',
            'tone': p == active ? 'warn' : 'accent',
          },
        if (used < nvsEntriesPerPage)
          {
            'label': 'free',
            'amount': nvsEntriesPerPage - used,
            'text': '',
            'tone': 'muted',
          },
      ],
      'note': erases == 0
          ? 'never erased'
          : 'erased $erases ${erases == 1 ? 'time' : 'times'}',
    });
  }
  const life = round * 100000;
  return {
    'draw': 'blocks',
    'rows': rows,
    'readouts': [
      _readout('Writes', countText(writes)),
      _readout('Most erases of a page', '$mostErased'),
      _readout(
        'The pages last',
        'about ${countText(life / 1e6)} million writes',
      ),
    ],
    'describe':
        'After ${countText(writes)} writes the entries have filled the five '
        'pages in turn, $nvsEntriesPerPage to a page, and the page used '
        'most has been erased $mostErased '
        '${mostErased == 1 ? 'time' : 'times'}. Each page takes about 100,000 '
        'erases, so the five last about ${countText(life / 1e6)} million '
        'writes.',
  };
}

/// The usual partition table on a 4 MB ESP32, as esp32 lesson 13 cites:
/// settings 20 KB, the boot note 8 KB, two program slots of 1.25 MB, files
/// 1.375 MB and a crash log of 64 KB.
const otaPartitions = <(String, int)>[
  ('settings', 20480),
  ('boot note', 8192),
  ('app0', 1310720),
  ('app1', 1310720),
  ('files', 1441792),
  ('crash log', 65536),
];

Map<String, Object?> _ota(LessonSceneArgs a) {
  final step = a.number('step', 1).round().clamp(1, 5);
  final confirms = a.raw['confirms'] == null || a.flag('confirms');
  final (running, boot, app1, text) = switch (step) {
    1 => (
      'app0',
      'app0',
      'empty',
      'app0 runs. app1 is free for the next program.',
    ),
    2 => (
      'app0',
      'app0',
      'being written',
      'The update arrives over Wi-Fi and is written into app1, while app0 '
          'keeps running.',
    ),
    3 => (
      'app0',
      'app1',
      'ready',
      'The whole program arrived and its checksum matches, so the boot note '
          'now says app1 and the board restarts.',
    ),
    4 => ('app1', 'app1', 'on trial', 'app1 starts on trial.'),
    _ =>
      confirms
          ? (
              'app1',
              'app1',
              'kept',
              'app1 says it works, so it stays. app0 is '
                  'now free for the next update.',
            )
          : (
              'app0',
              'app0',
              'rolled back',
              'app1 crashed before it said it '
                  'works, so the bootloader goes back to app0.',
            ),
  };
  return {
    'draw': 'blocks',
    'rows': [
      {
        'name': 'Flash',
        'amount': esp32Flash,
        'text': bytesText(esp32Flash),
        'width': 1.0,
        'segments': [
          for (final (name, size) in otaPartitions)
            {
              'label': name,
              'amount': size,
              'text': bytesText(size),
              'tone': name == running
                  ? 'accent'
                  : name == 'app1' && app1 != 'empty'
                  ? (app1 == 'rolled back' ? 'bad' : 'warn')
                  : name == 'boot note' && step == 3
                  ? 'warn'
                  : 'muted',
            },
        ],
      },
    ],
    'caption': text,
    'readouts': [
      _readout('Running', running),
      _readout('Boot note says', boot),
      _readout('app1', app1, tone: app1 == 'rolled back' ? 'bad' : null),
    ],
    'describe':
        'Step $step of 5. $text The flash holds settings 20 KB, the boot note '
        '8 KB, app0 and app1 of 1.25 MB each, files and a crash log.',
  };
}

Map<String, Object?> _gatt(Map<String, Object?>? trace) {
  if (trace == null) {
    return {
      'pending': true,
      'describe': 'The lesson runs in the simulator to read its GATT table.',
    };
  }
  final ble = (trace['ble'] as Map?)?.cast<String, Object?>() ?? const {};
  final name = ble['name'] as String?;
  final props = (ble['props'] as Map? ?? const {}).cast<String, Object?>();
  final values = (ble['characteristics'] as Map? ?? const {})
      .cast<String, Object?>();
  if (name == null || props.isEmpty) {
    return {
      'draw': 'tree',
      'nodes': const [],
      'problem': 'The lesson\'s run sets up no Bluetooth LE characteristics.',
      'describe': '',
    };
  }
  final services = <String, List<String>>{};
  for (final k in props.keys) {
    final cut = k.indexOf('/');
    services
        .putIfAbsent(k.substring(0, cut), () => [])
        .add(k.substring(cut + 1));
  }
  String short(String uuid) =>
      uuid.length > 13 ? '${uuid.substring(0, 8)}...' : uuid;
  final nodes = <Map<String, Object?>>[
    {'depth': 0, 'label': name, 'kind': 'device'},
  ];
  final said = <String>[];
  for (final MapEntry(key: s, value: chars) in services.entries) {
    nodes.add({'depth': 1, 'label': 'Service ${short(s)}', 'kind': 'service'});
    for (final c in chars) {
      final can = [for (final p in props['$s/$c'] as List) '$p'];
      final value = values['$s/$c'];
      nodes.add({
        'depth': 2,
        'label': 'Characteristic ${short(c)}',
        'kind': 'characteristic',
        'props': can,
        'value': ?value,
      });
      said.add('${short(c)} (${can.join(', ')})');
    }
  }
  final count = said.length;
  return {
    'draw': 'tree',
    'nodes': nodes,
    'readouts': [
      _readout('Name', name),
      _readout('Services', '${services.length}'),
      _readout('Characteristics', '$count'),
    ],
    'describe':
        'From the lesson\'s run: $name has ${services.length} '
        '${services.length == 1 ? 'service' : 'services'} with $count '
        '${count == 1 ? 'characteristic' : 'characteristics'}: '
        '${said.join(', and ')}.',
  };
}

// --------------------------------------------------------- the lesson's run

/// The board pins an SPI scene draws: clock, data out, data in and the
/// chip select [cs] (the board's own when not given).
List<String> spiScenePins(BoardSpec board, String? cs) {
  final spi = board.spi;
  if (spi == null) return const [];
  final (mosi, miso, sck, select) = spi;
  return [
    board.labelOf(sck),
    board.labelOf(mosi),
    board.labelOf(miso),
    cs ?? board.labelOf(select),
  ];
}

Map<String, Object?> _spi(
  LessonSceneArgs a,
  BoardSpec board,
  Map<String, Object?>? trace,
) {
  final pins = spiScenePins(board, a.raw['cs']);
  if (pins.isEmpty) {
    return {'problem': 'The ${board.name} has no SPI pins.', 'describe': ''};
  }
  final n = a.number('byte', 1).round();
  if (trace == null) {
    return {
      'pending': true,
      'pins': pins,
      'describe': 'The lesson runs in the simulator to draw SPI byte $n.',
    };
  }
  if (trace['problem'] case final String why) {
    return {'problem': why, 'describe': ''};
  }
  final from = (trace['from_us'] as num?)?.toDouble() ?? 0;
  final to = (trace['to_us'] as num?)?.toDouble() ?? 1;
  final names = ['SCK', 'MOSI', 'MISO', 'CS'];
  final got = <String, Map<String, Object?>>{
    for (final p in (trace['pins'] as List? ?? const []))
      '${(p as Map)['pin']}': p.cast<String, Object?>(),
  };
  final lanes = <Map<String, Object?>>[];
  for (final (i, pin) in pins.indexed) {
    final p = got[pin];
    lanes.add({
      'name': '${names[i]} $pin',
      'levels': [
        for (final c in p?['levels'] as List? ?? const [])
          [((c as List)[0] as num) - from, c[1] as num],
      ],
    });
  }
  final byte = [
    for (final b in trace['spi'] as List? ?? const [])
      if ((b as Map)['picked'] == true) b.cast<String, Object?>(),
  ].firstOrNull;
  if (byte == null) {
    return {'problem': 'The run sent no SPI byte $n.', 'describe': ''};
  }
  final mosi = byte['mosi'] as int;
  final miso = byte['miso'] as int;
  final answered = byte['answered'] == true;
  final bitUs = (byte['bit_ns'] as num) / 1000;
  final start = (byte['at'] as num) - from;
  final msb = byte['msb_first'] != false;
  final marks = <Map<String, Object?>>[];
  for (var i = 0; i < 8; i++) {
    final shift = msb ? 7 - i : i;
    marks.add({
      'lane': 1,
      'from': start + i * bitUs,
      'to': start + (i + 1) * bitUs,
      'label': '${(mosi >> shift) & 1}',
    });
  }
  marks.add({
    'lane': 0,
    'from': start,
    'to': start + 8 * bitUs,
    'label': '8 clocks',
  });
  final hz = 1e6 / bitUs;
  return {
    'lanes': lanes,
    'span': to - from,
    'unit': 'us',
    'marks': marks,
    'readouts': [
      _readout('Sent on MOSI', '${_hex(mosi)} = ${_bin(mosi)}'),
      _readout(
        'Clock',
        '${_trim(hz / 1e6, 2)} MHz, mode ${byte['mode']}, '
            '${msb ? 'highest' : 'lowest'} bit first',
      ),
      _readout(
        'Back on MISO',
        answered ? '${_hex(miso)} = ${_bin(miso)}' : 'floating, so 0xFF',
        tone: answered ? null : 'warn',
      ),
    ],
    'describe':
        'SPI byte $n of the lesson\'s run, from the simulator\'s pin history: '
        'the clock on ${pins[0]} pulses eight times, one bit each '
        '${timeText(bitUs / 1e6)}, while ${pins[1]} sends ${_hex(mosi)}, '
        '${_bin(mosi)}, ${msb ? 'highest' : 'lowest'} bit first. '
        '${answered ? 'The selected device answers ${_hex(miso)} on ${pins[2]}.' : 'Nothing drives ${pins[2]}, so the board reads 0xFF.'}'
        ' ${pins[3]} frames the byte.',
  };
}

/// The data pin a WS2812 scene draws: [given], else the pin the circuit's
/// LED strip is wired to.
String? ws2812Pin(String? given, String? circuit) {
  if (given != null) return given;
  final c = circuit == null ? null : loadCircuit(circuit).circuit;
  if (c == null) return null;
  final strips = {
    for (final p in c.parts)
      if (p.kind == 'led_strip') p.id,
  };
  for (final n in c.nets) {
    if (!n.pins.any((p) => strips.contains(p.owner) && p.pin == 'din')) {
      continue;
    }
    for (final p in n.pins) {
      if (p.isBoard) return p.pin;
    }
  }
  return null;
}

Map<String, Object?> _ws2812(
  LessonSceneArgs a,
  BoardSpec board,
  String? circuit,
  Map<String, Object?>? trace,
) {
  final pin = ws2812Pin(a.raw['pin'], circuit);
  if (pin == null) {
    return {
      'problem': 'pin names the LEDs\' data pin, such as GPIO38.',
      'describe': '',
    };
  }
  final n = a.number('frame', 1).round();
  final ledNo = a.number('led', 1).round();
  if (trace == null) {
    return {
      'pending': true,
      'pin': pin,
      'describe': 'The lesson runs in the simulator to draw frame $n.',
    };
  }
  final gpio = board.resolve(pin)?.gpio;
  final frames = [
    for (final f in trace['frames'] as List? ?? const [])
      if ((f as Map)['gpio'] == gpio) f.cast<String, Object?>(),
  ];
  if (n < 1 || n > frames.length) {
    return {
      'problem': frames.isEmpty
          ? 'The lesson\'s run sends no LED frames on $pin.'
          : 'The lesson\'s run sends ${frames.length} frames on $pin, so '
                'there is no frame $n.',
      'describe': '',
    };
  }
  final f = frames[n - 1];
  final bytes = [for (final b in f['bytes'] as List) b as int];
  final leds = bytes.length ~/ 3;
  if (ledNo < 1 || ledNo > leds) {
    return {
      'problem':
          'Frame $n holds $leds ${leds == 1 ? 'LED' : 'LEDs'}, so '
          'there is no LED $ledNo.',
      'describe': '',
    };
  }
  String hex(int v) => v.toRadixString(16).padLeft(2, '0');
  String colourOf(int i) =>
      '#${hex(bytes[i * 3 + 1])}${hex(bytes[i * 3])}${hex(bytes[i * 3 + 2])}';
  final g = bytes[(ledNo - 1) * 3],
      r = bytes[(ledNo - 1) * 3 + 1],
      b = bytes[(ledNo - 1) * 3 + 2];
  const bitUs = LedStripModel.bitNs / 1000;
  const oneUs = LedStripModel.oneHighNs / 1000;
  const zeroUs = LedStripModel.zeroHighNs / 1000;
  final levels = <List<num>>[
    [0, 0],
  ];
  final marks = <Map<String, Object?>>[];
  for (final (j, (name, v)) in [('G', g), ('R', r), ('B', b)].indexed) {
    for (var i = 0; i < 8; i++) {
      final t = (j * 8 + i) * bitUs + 1;
      final bit = (v >> (7 - i)) & 1;
      levels
        ..add([t, 1])
        ..add([t + (bit == 1 ? oneUs : zeroUs), 0]);
    }
    marks.add({
      'lane': 0,
      'from': j * 8 * bitUs + 1,
      'to': (j + 1) * 8 * bitUs + 1,
      'label': '$name ${_hex(v)}',
    });
  }
  final span = 24 * bitUs + 2;
  final frameUs = leds * 24 * bitUs;
  return {
    'lanes': [
      {'name': 'DIN $pin', 'levels': levels},
    ],
    'span': span,
    'unit': 'us',
    'marks': marks,
    'swatches': [
      for (var i = 0; i < leds; i++)
        {'color': colourOf(i), 'label': '${i + 1}', 'lit': i == ledNo - 1},
    ],
    'readouts': [
      _readout(
        'LED $ledNo',
        '${colourOf(ledNo - 1)}: red $r, green $g, blue $b',
      ),
      _readout('Sent as', 'G ${_hex(g)}, R ${_hex(r)}, B ${_hex(b)}'),
      _readout(
        'Frame $n',
        '$leds x 24 bits, ${timeText(frameUs / 1e6)}, then a low of 50 us',
      ),
    ],
    'describe':
        'Frame $n of the lesson\'s run on $pin, at '
        '${_trim((f['at_ms'] as num).toDouble(), 1)} ms: LED $ledNo gets '
        'green ${_hex(g)}, red ${_hex(r)} and blue ${_hex(b)}, in that order, '
        'highest bit first. Each bit takes 1.25 us: high for 0.8 us for a 1 '
        'and 0.4 us for a 0. A low of 50 us then shows the colours.',
  };
}
