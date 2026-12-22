/// The ld2410 library, version 0.2.2: the LD2410 24 GHz presence radar on
/// a serial port. The calls are the library's own, ported line by line:
/// it reads the radar's data frames from the port and sends it command
/// frames, waiting for each acknowledgement, so the radar part answers it
/// as it answers the compiled library.
///
/// API and code from
/// https://github.com/ncmreynolds/ld2410/blob/v0.2.2/src/ld2410.h and
/// https://github.com/ncmreynolds/ld2410/blob/v0.2.2/src/ld2410.cpp
library;

import '../core_lib.dart' show SerialPort;
import '../natives.dart';
import '../runtime.dart';
import '../types.dart';

const _dataHeader = [0xF4, 0xF3, 0xF2, 0xF1];
const _commandHeader = [0xFD, 0xFC, 0xFB, 0xFA];
const _maxFrame = 64;
const _bufferSize = 256;

class Ld2410Model implements NativeObject {
  Ld2410Model(this.m);
  final Machine m;
  SerialPort? port;

  /// The public members, in the header's order.
  @override
  final List<Object?> slots = [0, 0, 0, 0, 0, 0, 0, zeroBytes(9), zeroBytes(9)];
  static const major = 0, minor = 1, bugfix = 2, maxGate = 3;
  static const maxMovingGate = 4, maxStationaryGate = 5, idleTime = 6;
  static const motionSens = 7, stationarySens = 8;

  final int uartTimeout = 100;
  int lastPacket = -(1 << 32);
  final int commandTimeout = 100;
  int latestAck = 0;
  bool latestSuccess = false;
  final List<int> frame = List.filled(_maxFrame, 0);
  int position = 0;
  bool ackFrame = false;
  int targetType = 0;
  int movingDistance = 0, movingEnergy = 0;
  int stationaryDistance = 0, stationaryEnergy = 0;
  int detectionDistance = 0;
  final List<int> motionEnergy = List.filled(9, 0);
  final List<int> stillEnergy = List.filled(9, 0);
  bool engineeringReceived = false;
  int lastValidFrameLength = 0;
  int cmdSeq = 0, cmdAckSeq = 0, expectedAck = 0;
  final List<int> ring = List.filled(_bufferSize, 0);
  int head = 0, tail = 0;

  /// What one turn round a waiting loop costs, as `yield()` does.
  static const _pollUs = 200;

  int get _now => m.millis32;

  void _add(int byte) {
    ring[head] = byte;
    head = (head + 1) % _bufferSize;
    if (head == tail) tail = (tail + 1) % _bufferSize;
  }

  int? _take() {
    if (head == tail) return null;
    final b = ring[tail];
    tail = (tail + 1) % _bufferSize;
    return b;
  }

  bool _available() {
    m.sync();
    return m.hal.serialAvailable(port!.port) > 0;
  }

  int _readByte() => m.hal.serialRead(port!.port) & 0xFF;

  void _write(int byte) {
    m.sync();
    m.hal.serialWrite(port!.port, byte & 0xFF);
  }

  bool begin(SerialPort p, bool wait) {
    port = p;
    if (!wait) return true;
    final start = _now;
    while (((_now - start) & 0xFFFFFFFF) < 1000) {
      if (requestFirmwareVersion()) return true;
      m.advance(_pollUs);
    }
    return false;
  }

  bool isConnected() {
    if (((_now - lastPacket) & 0xFFFFFFFF) < uartTimeout) return true;
    return _readFrame();
  }

  bool read() {
    var fresh = false;
    while (_available()) {
      _add(_readByte());
      fresh = true;
    }
    final processed = _readFrame();
    return fresh || processed;
  }

  bool _frameEnd() {
    final p = position;
    if (ackFrame) {
      return frame[0] == 0xFD &&
          frame[1] == 0xFC &&
          frame[2] == 0xFB &&
          frame[3] == 0xFA &&
          frame[p - 4] == 0x04 &&
          frame[p - 3] == 0x03 &&
          frame[p - 2] == 0x02 &&
          frame[p - 1] == 0x01;
    }
    return frame[0] == 0xF4 &&
        frame[1] == 0xF3 &&
        frame[2] == 0xF2 &&
        frame[3] == 0xF1 &&
        frame[p - 4] == 0xF8 &&
        frame[p - 3] == 0xF7 &&
        frame[p - 2] == 0xF6 &&
        frame[p - 1] == 0xF5;
  }

  bool _readFrame() {
    int? b;
    while ((b = _take()) != null) {
      final byte = b!;
      final pos = position;
      if (pos == 0) {
        if (byte == 0xF4) {
          frame[0] = byte;
          position = 1;
          ackFrame = false;
        } else if (byte == 0xFD) {
          frame[0] = byte;
          position = 1;
          ackFrame = true;
        }
        continue;
      }
      if (pos < 4) {
        final expected = (ackFrame ? _commandHeader : _dataHeader)[pos];
        if (byte == expected) {
          frame[pos] = byte;
          position = pos + 1;
        } else if (byte == 0xF4) {
          frame[0] = byte;
          position = 1;
          ackFrame = false;
        } else if (byte == 0xFD) {
          frame[0] = byte;
          position = 1;
          ackFrame = true;
        } else {
          position = 0;
        }
        continue;
      }
      frame[pos] = byte;
      position = pos + 1;
      if (pos == 5) {
        final intra = frame[4] | (frame[5] << 8);
        if (intra == 0 || intra + 10 > _maxFrame) position = 0;
        continue;
      }
      if (pos < 6) continue;
      final intra = frame[4] | (frame[5] << 8);
      if (position < intra + 10) continue;
      final footerOk = _frameEnd();
      final wasAck = ackFrame;
      var ok = false;
      if (footerOk) ok = wasAck ? _parseCommand() : _parseData();
      position = 0;
      if (ok) return true;
    }
    return false;
  }

  bool _parseData() {
    final intra = frame[4] | (frame[5] << 8);
    if (position != intra + 10) return false;
    final type = frame[6];
    if (type != 0x01 && type != 0x02) return false;
    if (frame[7] != 0xAA ||
        frame[intra + 4] != 0x55 ||
        frame[intra + 5] != 0x00) {
      return false;
    }
    targetType = frame[8];
    movingDistance = frame[9] | (frame[10] << 8);
    movingEnergy = frame[11];
    stationaryDistance = frame[12] | (frame[13] << 8);
    stationaryEnergy = frame[14];
    detectionDistance = frame[15] | (frame[16] << 8);
    if (type == 0x01 && intra >= 33) {
      for (var g = 0; g < 9; g++) {
        motionEnergy[g] = frame[19 + g];
        stillEnergy[g] = frame[28 + g];
      }
      engineeringReceived = true;
    }
    lastValidFrameLength = position;
    lastPacket = _now;
    return true;
  }

  void _beginCommand(int op) {
    expectedAck = op;
    cmdSeq = (cmdSeq + 1) & 0xFF;
    // With the read task running, the task owns the port and the buffer.
    if (taskRunning) return;
    tail = head;
    position = 0;
    while (_available()) {
      _readByte();
    }
  }

  bool _waitForAck(int op, int timeoutMs) {
    final start = _now;
    while (((_now - start) & 0xFFFFFFFF) < timeoutMs) {
      if (!taskRunning) {
        while (_available()) {
          _add(_readByte());
        }
        _readFrame();
      }
      if (cmdAckSeq == cmdSeq && latestAck == op) return latestSuccess;
      // vTaskDelay(pdMS_TO_TICKS(1)) while the task reads, else yield().
      m.advance(taskRunning ? 1000 : _pollUs);
    }
    return false;
  }

  // ------------------------------------------- the ESP32's read task

  /// Whether autoReadTask's task runs: taskHandle_ is set.
  bool taskRunning = false;
  bool _taskAdded = false;
  int _taskNext = 0;

  /// autoReadTask: a FreeRTOS task that drains the port into the buffer
  /// and parses it, then waits 10 ms, for ever. It runs beside the sketch,
  /// as time passes, a millisecond tick at a time.
  bool autoReadTask() {
    if (taskRunning) return true;
    taskRunning = true;
    _taskNext = m.hal.micros;
    if (!_taskAdded) {
      _taskAdded = true;
      m.timeHooks.add(_taskStep);
    }
    return true;
  }

  void stopAutoReadTask() => taskRunning = false;

  void _taskStep() {
    final p = port;
    if (!taskRunning || p == null) return;
    final now = m.hal.micros;
    if (now < _taskNext) return;
    _taskNext = now + 10000;
    var fresh = false;
    while (m.hal.serialAvailable(p.port) > 0) {
      _add(m.hal.serialRead(p.port) & 0xFF);
      fresh = true;
    }
    if (fresh) _readFrame();
  }

  bool _parseCommand() {
    final intra = frame[4] + (frame[5] << 8);
    final ack = frame[6];
    final success = frame[8] == 0x00 && frame[9] == 0x00;
    latestAck = ack;
    latestSuccess = success;
    if (ack == expectedAck) cmdAckSeq = cmdSeq;
    bool okIf(bool known) {
      if (!known) return false;
      if (success) lastPacket = _now;
      return success;
    }

    if (intra == 8 && ack == 0xFF) return okIf(true);
    if (intra == 4 && (ack == 0xFE || ack == 0x60 || ack == 0x64)) {
      return okIf(true);
    }
    if (intra == 28 && ack == 0x61) {
      if (!success) return false;
      lastPacket = _now;
      slots[maxGate] = frame[11];
      slots[maxMovingGate] = frame[12];
      slots[maxStationaryGate] = frame[13];
      final ms = slots[motionSens] as List<Object?>;
      final ss = slots[stationarySens] as List<Object?>;
      for (var i = 0; i < 9; i++) {
        ms[i] = frame[14 + i];
        ss[i] = frame[23 + i];
      }
      slots[idleTime] = frame[32] + (frame[33] << 8);
      return true;
    }
    if (intra == 12 && ack == 0xA0) {
      if (!success) return false;
      slots[major] = frame[13];
      slots[minor] = frame[12];
      slots[bugfix] =
          frame[14] + (frame[15] << 8) + (frame[16] << 16) + (frame[17] << 24);
      lastPacket = _now;
      return true;
    }
    if (intra == 4 && (ack == 0xA2 || ack == 0xA3)) return okIf(true);
    if (success) {
      lastValidFrameLength = position;
      lastPacket = _now;
      return true;
    }
    return false;
  }

  void _command(List<int> body) {
    for (final b in _commandHeader) {
      _write(b);
    }
    _write(body.length & 0xFF);
    _write(body.length >> 8);
    for (final b in body) {
      _write(b);
    }
    for (final b in const [0x04, 0x03, 0x02, 0x01]) {
      _write(b);
    }
  }

  bool _enterConfig() {
    _beginCommand(0xFF);
    _command(const [0xFF, 0x00, 0x01, 0x00]);
    return _waitForAck(0xFF, commandTimeout);
  }

  bool _leaveConfig() {
    _beginCommand(0xFE);
    _command(const [0xFE, 0x00]);
    return _waitForAck(0xFE, commandTimeout);
  }

  /// Enter configuration mode, send one command, wait for its ACK, leave:
  /// the shape every request in the library has.
  bool _request(int op, List<int> body, {bool restart = false}) {
    if (_enterConfig()) {
      m.advance(50000);
      _beginCommand(op);
      _command(body);
      final ok = _waitForAck(op, commandTimeout);
      m.advance(50000);
      _leaveConfig();
      if (ok && restart) {
        while (_available()) {
          _readByte();
        }
        m.advance(800000);
        while (_available()) {
          _readByte();
        }
        tail = head;
        position = 0;
      }
      return ok;
    }
    m.advance(50000);
    _leaveConfig();
    return false;
  }

  bool requestFirmwareVersion() => _request(0xA0, const [0xA0, 0x00]);
  bool requestCurrentConfiguration() => _request(0x61, const [0x61, 0x00]);
  bool requestRestart() => _request(0xA3, const [0xA3, 0x00], restart: true);
  bool requestFactoryReset() => _request(0xA2, const [0xA2, 0x00]);
  bool startEngineering() => _request(0x62, const [0x62, 0x00]);
  bool endEngineering() => _request(0x63, const [0x63, 0x00]);

  bool setMaxValues(int moving, int stationary, int idle) => _request(0x60, [
    0x60, 0x00, 0x00, 0x00, moving & 0xFF, (moving >> 8) & 0xFF, 0x00, 0x00, //
    0x01, 0x00, stationary & 0xFF, (stationary >> 8) & 0xFF, 0x00, 0x00,
    0x02, 0x00, idle & 0xFF, (idle >> 8) & 0xFF, 0x00, 0x00,
  ]);

  bool setGateSensitivity(int gate, int moving, int stationary) =>
      _request(0x64, [
        0x64, 0x00, 0x00, 0x00, gate & 0xFF, 0x00, 0x00, 0x00, //
        0x01, 0x00, moving & 0xFF, 0x00, 0x00, 0x00,
        0x02, 0x00, stationary & 0xFF, 0x00, 0x00, 0x00,
      ]);
}

Ld2410Model _l(Object? o) => o as Ld2410Model;

NativeFn _get(Object Function(Ld2410Model l) f, CType Function(Types t) ty) =>
    NativeFn((c) {
      c.need(0);
      final self = c.selfEv;
      return Bound(ty(c.t), (s) {
        final v = f(_l(self(s)));
        return v is bool ? (v ? 1 : 0) : v;
      });
    });

final ld2410Class = NativeClass(
  'ld2410',
  construct: (c) {
    c.need(0);
    final m = c.m;
    return Bound(c.t.void_, (_) => Ld2410Model(m));
  },
  fields: {
    'firmware_major_version': NativeField(Ld2410Model.major, (t) => t.uchar),
    'firmware_minor_version': NativeField(Ld2410Model.minor, (t) => t.uchar),
    'firmware_bugfix_version': NativeField(Ld2410Model.bugfix, (t) => t.ulong),
    'max_gate': NativeField(Ld2410Model.maxGate, (t) => t.uchar),
    'max_moving_gate': NativeField(Ld2410Model.maxMovingGate, (t) => t.uchar),
    'max_stationary_gate': NativeField(
      Ld2410Model.maxStationaryGate,
      (t) => t.uchar,
    ),
    'sensor_idle_time': NativeField(Ld2410Model.idleTime, (t) => t.ushort),
    'motion_sensitivity': NativeField(
      Ld2410Model.motionSens,
      (t) => ArrayType(t.uchar, 9),
    ),
    'stationary_sensitivity': NativeField(
      Ld2410Model.stationarySens,
      (t) => ArrayType(t.uchar, 9),
    ),
  },
  methods: {
    'begin': NativeFn((c) {
      c.need(1, 2);
      final self = c.selfEv;
      final stream = c.raw(0);
      final wait = c.n > 1 ? c.boolean(1) : (_) => 1;
      return Bound(
        c.t.bool_,
        (s) => _l(self(s)).begin(nativeArg<SerialPort>(stream(s)), wait(s) == 1)
            ? 1
            : 0,
      );
    }),
    'debug': NativeFn((c) {
      c.need(1);
      return voidCall(c, (_) {});
    }),
    'isConnected': _get((l) => l.isConnected(), (t) => t.bool_),
    'read': _get((l) => l.read(), (t) => t.bool_),
    'presenceDetected': _get((l) => l.targetType != 0, (t) => t.bool_),
    'stationaryTargetDetected': _get(
      (l) =>
          l.targetType & 0x02 != 0 &&
          l.stationaryDistance > 0 &&
          l.stationaryEnergy > 0,
      (t) => t.bool_,
    ),
    'stationaryTargetDistance': _get(
      (l) => l.stationaryDistance,
      (t) => t.ushort,
    ),
    'stationaryTargetEnergy': _get((l) => l.stationaryEnergy, (t) => t.uchar),
    'movingTargetDetected': _get(
      (l) =>
          l.targetType & 0x01 != 0 &&
          l.movingDistance > 0 &&
          l.movingEnergy > 0,
      (t) => t.bool_,
    ),
    'movingTargetDistance': _get((l) => l.movingDistance, (t) => t.ushort),
    'movingTargetEnergy': _get(
      (l) => l.movingEnergy > 100 ? 100 : l.movingEnergy,
      (t) => t.uchar,
    ),
    'detectionDistance': _get((l) => l.detectionDistance, (t) => t.ushort),
    'movingEnergyAtGate': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final g = c.u8(0);
      return Bound(c.t.uchar, (s) {
        final gate = g(s) as int;
        return gate >= 9 ? 0 : _l(self(s)).motionEnergy[gate];
      });
    }),
    'stationaryEnergyAtGate': NativeFn((c) {
      c.need(1);
      final self = c.selfEv;
      final g = c.u8(0);
      return Bound(c.t.uchar, (s) {
        final gate = g(s) as int;
        return gate >= 9 ? 0 : _l(self(s)).stillEnergy[gate];
      });
    }),
    'engineeringRetrieved': _get((l) => l.engineeringReceived, (t) => t.bool_),
    'requestFirmwareVersion': _get(
      (l) => l.requestFirmwareVersion(),
      (t) => t.bool_,
    ),
    'requestCurrentConfiguration': _get(
      (l) => l.requestCurrentConfiguration(),
      (t) => t.bool_,
    ),
    'requestRestart': _get((l) => l.requestRestart(), (t) => t.bool_),
    'requestFactoryReset': _get((l) => l.requestFactoryReset(), (t) => t.bool_),
    'requestStartEngineeringMode': _get(
      (l) => l.startEngineering(),
      (t) => t.bool_,
    ),
    'requestEndEngineeringMode': _get(
      (l) => l.endEngineering(),
      (t) => t.bool_,
    ),
    'isAutoReadTaskRunning': _get((l) => l.taskRunning, (t) => t.bool_),
    'autoReadTask': NativeFn((c) {
      c.need(0, 3);
      if (!c.board.isEsp32Family) {
        c.error(
          'ld2410.autoReadTask is only in the ESP32 build of the library.',
        );
      }
      final self = c.selfEv;
      return Bound(c.t.bool_, (s) => _l(self(s)).autoReadTask() ? 1 : 0);
    }),
    'stopAutoReadTask': NativeFn((c) {
      if (!c.board.isEsp32Family) {
        c.error(
          'ld2410.stopAutoReadTask is only in the ESP32 build of the library.',
        );
      }
      final self = c.selfEv;
      return voidCall(c, (s) => _l(self(s)).stopAutoReadTask());
    }),
    'setMaxValues': NativeFn((c) {
      c.need(3);
      final self = c.selfEv;
      final a = c.u16(0), b = c.u16(1), d = c.u16(2);
      return Bound(
        c.t.bool_,
        (s) => _l(self(s)).setMaxValues(a(s) as int, b(s) as int, d(s) as int)
            ? 1
            : 0,
      );
    }),
    'setGateSensitivityThreshold': NativeFn((c) {
      c.need(3);
      final self = c.selfEv;
      final a = c.u8(0), b = c.u8(1), d = c.u8(2);
      return Bound(
        c.t.bool_,
        (s) =>
            _l(self(s))
                .setGateSensitivity(a(s) as int, b(s) as int, d(s) as int)
            ? 1
            : 0,
      );
    }),
  },
);

final ld2410Library = Library(
  name: 'ld2410',
  headers: const ['ld2410.h'],
  macros: const {'LD2410_MAX_FRAME_LENGTH': '64', 'LD2410_BUFFER_SIZE': '256'},
  classes: [ld2410Class],
);
