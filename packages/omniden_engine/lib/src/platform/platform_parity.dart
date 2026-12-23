/// The one source of what each feature does on each platform the app is
/// built for. `docs/design/platform-parity-design.md` renders its tables
/// from this list (`dart run tool/platform_parity_doc.dart`), and a test
/// fails when a feature has no path on a platform and no recorded reason.
library;

/// The platforms the app is built for.
enum AppPlatform {
  android('Android'),
  ios('iOS'),
  macos('macOS'),
  windows('Windows'),
  linux('Linux');

  const AppPlatform(this.label);

  final String label;

  /// The platform for `Platform.operatingSystem`, or null for one the app
  /// is not built for.
  static AppPlatform? fromOperatingSystem(String os) => switch (os) {
    'android' => android,
    'ios' => ios,
    'macos' => macos,
    'windows' => windows,
    'linux' => linux,
    _ => null,
  };
}

/// How a feature reaches the user on one platform.
enum PathKind {
  /// This device does it itself.
  native,

  /// The hub computer does it, and this device is its screen.
  hub,

  /// An Omni Den board on the network does it (an IR LED, a relay).
  board,

  /// A platform rule forbids it. [PlatformPath.rule] names the rule and
  /// [PlatformPath.how] says what the app shows instead.
  blocked,

  /// Not built on this platform yet. [PlatformPath.plan] says how it gets
  /// closed.
  open,
}

/// One feature on one platform.
class PlatformPath {
  const PlatformPath.native(this.how)
    : kind = PathKind.native,
      rule = null,
      plan = null;

  /// Through the hub. [plan], when given, is the native path still to
  /// build on this platform.
  const PlatformPath.hub(this.how, {this.plan})
    : kind = PathKind.hub,
      rule = null;

  const PlatformPath.board(this.how)
    : kind = PathKind.board,
      rule = null,
      plan = null;

  const PlatformPath.blocked(this.how, {required String this.rule})
    : kind = PathKind.blocked,
      plan = null;

  const PlatformPath.open(this.how, {required String this.plan})
    : kind = PathKind.open,
      rule = null;

  final PathKind kind;

  /// A short line on how it works there, or what shows instead.
  final String how;

  /// The platform rule that forbids it, for [PathKind.blocked].
  final String? rule;

  /// How the gap gets closed, for [PathKind.open], and the native path
  /// still planned for a [PathKind.hub] one.
  final String? plan;

  /// Whether the user can do it from this device today.
  bool get works =>
      kind == PathKind.native || kind == PathKind.hub || kind == PathKind.board;
}

/// One row of the matrix.
class ParityFeature {
  const ParityFeature(this.id, this.area, this.name, this.on);

  final String id;
  final String area;
  final String name;
  final Map<AppPlatform, PlatformPath> on;

  PlatformPath operator [](AppPlatform platform) => on[platform]!;
}

/// The areas, in the order the doc shows them.
const parityAreas = [
  'Device control',
  'Adding and pairing',
  'Automations',
  'Widgets and quick controls',
  'TV tools',
  'Boards and serial',
  'Maker tools',
  'Learn, simulator and workbench',
  'Backup',
  'Hub',
  'Agents',
  'Notifications and voice',
  'Updates',
];

const _all = AppPlatform.values;

Map<AppPlatform, PlatformPath> _everywhere(String how) => {
  for (final p in _all) p: PlatformPath.native(how),
};

const _closedRule =
    'iOS suspends an app soon after it leaves the screen and has no '
    'long-running background service an app may start';
const _phoneSensorsHub =
    'From a phone in the same home: its readings reach the engine this '
    'device shows';
const _windowsSerialPlan =
    'Open COM ports through the Win32 serial calls over FFI, the way the '
    'native serial layer does on macOS and Linux, and list them with '
    'SetupAPI.';

/// Every feature, by area.
final List<ParityFeature> platformParity = List.unmodifiable(<ParityFeature>[
  // Device control.
  ParityFeature(
    'udp_devices',
    'Device control',
    'Devices over UDP and TCP sockets',
    _everywhere('Engine sockets'),
  ),
  ParityFeature(
    'http_devices',
    'Device control',
    'Devices over HTTP and WebSocket',
    _everywhere('Engine HTTP client'),
  ),
  ParityFeature(
    'mqtt_devices',
    'Device control',
    'Devices over MQTT',
    _everywhere('Engine MQTT client'),
  ),
  ParityFeature(
    'tuya_local',
    'Device control',
    'Tuya devices on the LAN',
    _everywhere('Engine Tuya channel'),
  ),
  ParityFeature(
    'tuya_cloud',
    'Device control',
    'Tuya devices through their cloud',
    _everywhere('Engine cloud client'),
  ),
  ParityFeature(
    'adb_devices',
    'Device control',
    'Android TVs and phones over ADB, with Wireless Debugging pairing',
    _everywhere('Engine ADB client, TLS and pairing in Dart'),
  ),
  ParityFeature(
    'tv_remote',
    'Device control',
    'TVs over their remote protocols',
    _everywhere('Engine TV links'),
  ),
  ParityFeature('broadcast', 'Device control', 'Wake-on-LAN and broadcasts', {
    AppPlatform.android: const PlatformPath.native(
      'Engine sockets, with a multicast lock',
    ),
    AppPlatform.ios: const PlatformPath.hub(
      'Through the hub until the multicast entitlement is granted',
    ),
    AppPlatform.macos: const PlatformPath.native('Engine sockets'),
    AppPlatform.windows: const PlatformPath.native('Engine sockets'),
    AppPlatform.linux: const PlatformPath.native('Engine sockets'),
  }),
  ParityFeature('ble_scan', 'Device control', 'Bluetooth LE scanning', {
    AppPlatform.android: const PlatformPath.native('Bluetooth LE plugin'),
    AppPlatform.ios: const PlatformPath.native('Bluetooth LE plugin'),
    AppPlatform.macos: const PlatformPath.native('Bluetooth LE plugin'),
    AppPlatform.windows: const PlatformPath.native('Bluetooth LE plugin'),
    AppPlatform.linux: const PlatformPath.open(
      'Not shown: the plugin has no Linux backend',
      plan:
          'A BLE radio over the Linux Bluetooth daemon\'s D-Bus interface '
          'behind the same BleRadio the scanner uses.',
    ),
  }),
  ParityFeature('ir_send', 'Device control', 'Sending IR codes', {
    AppPlatform.android: const PlatformPath.native(
      'The phone\'s IR blaster, or a board',
    ),
    AppPlatform.ios: const PlatformPath.board(
      'A board with an IR LED, or a phone with a blaster',
    ),
    AppPlatform.macos: const PlatformPath.board('A board with an IR LED'),
    AppPlatform.windows: const PlatformPath.board('A board with an IR LED'),
    AppPlatform.linux: const PlatformPath.board('A board with an IR LED'),
  }),

  // Adding and pairing.
  ParityFeature('add_scan', 'Adding and pairing', 'Finding devices to add', {
    AppPlatform.android: const PlatformPath.native('mDNS, SSDP and Tuya scans'),
    AppPlatform.ios: const PlatformPath.hub(
      'The hub scans until the multicast entitlement is granted',
    ),
    AppPlatform.macos: const PlatformPath.native('mDNS, SSDP and Tuya scans'),
    AppPlatform.windows: const PlatformPath.native('mDNS, SSDP and Tuya scans'),
    AppPlatform.linux: const PlatformPath.native('mDNS, SSDP and Tuya scans'),
  }),
  ParityFeature(
    'add_by_hand',
    'Adding and pairing',
    'Adding by hand, guided steps and pairing',
    _everywhere('Engine add and pair commands'),
  ),
  ParityFeature('nfc_tags', 'Adding and pairing', 'Writing NFC tags', {
    AppPlatform.android: const PlatformPath.native('Reader mode'),
    AppPlatform.ios: const PlatformPath.native(
      'Reader session, once NFC tag reading is enabled for the app',
    ),
    AppPlatform.macos: const PlatformPath.open(
      'Hidden: write tags from a phone',
      plan: 'USB smart-card NFC readers through the PC/SC interface.',
    ),
    AppPlatform.windows: const PlatformPath.open(
      'Hidden: write tags from a phone',
      plan: 'USB smart-card NFC readers through the PC/SC interface.',
    ),
    AppPlatform.linux: const PlatformPath.open(
      'Hidden: write tags from a phone',
      plan: 'USB smart-card NFC readers through the PC/SC interface.',
    ),
  }),

  // Automations.
  ParityFeature(
    'rules',
    'Automations',
    'Making and editing automations and scenes',
    _everywhere('Engine rule commands'),
  ),
  ParityFeature(
    'runs_closed',
    'Automations',
    'Automations running with the app closed',
    {
      AppPlatform.android: const PlatformPath.native('Foreground service'),
      AppPlatform.ios: const PlatformPath.hub(
        'The hub runs them. In-app, only while open',
      ),
      AppPlatform.macos: const PlatformPath.hub(
        'omni hub on this or another computer',
      ),
      AppPlatform.windows: const PlatformPath.hub('A hub on another computer'),
      AppPlatform.linux: const PlatformPath.hub(
        'omni hub on this or another computer',
      ),
    },
  ),
  ParityFeature(
    'trigger_time',
    'Automations',
    'Time, sun, device and variable triggers',
    _everywhere('Engine flow engine'),
  ),
  ParityFeature(
    'trigger_presence',
    'Automations',
    'Someone home, by their phone on the Wi-Fi',
    _everywhere('Engine presence'),
  ),
  ParityFeature(
    'trigger_place',
    'Automations',
    'Arriving at and leaving a place',
    {
      AppPlatform.android: const PlatformPath.native('Geofences'),
      AppPlatform.ios: const PlatformPath.native(
        'Region monitoring, 20 places',
      ),
      AppPlatform.macos: const PlatformPath.hub(_phoneSensorsHub),
      AppPlatform.windows: const PlatformPath.hub(_phoneSensorsHub),
      AppPlatform.linux: const PlatformPath.hub(_phoneSensorsHub),
    },
  ),
  ParityFeature('trigger_nfc', 'Automations', 'Scanning an NFC tag', {
    AppPlatform.android: const PlatformPath.native(
      'Reader mode, and tags scanned with the app closed',
    ),
    AppPlatform.ios: const PlatformPath.native(
      'Reader session while the app is open',
    ),
    AppPlatform.macos: const PlatformPath.hub(_phoneSensorsHub),
    AppPlatform.windows: const PlatformPath.hub(_phoneSensorsHub),
    AppPlatform.linux: const PlatformPath.hub(_phoneSensorsHub),
  }),
  ParityFeature('trigger_shake', 'Automations', 'Shaking the phone', {
    AppPlatform.android: const PlatformPath.native('Motion sensor'),
    AppPlatform.ios: const PlatformPath.open(
      'Hidden',
      plan:
          'The motion sensor on omniden/phone_sensors while the app is open, '
          'and the system\'s back-tap automation calling an app intent.',
    ),
    AppPlatform.macos: const PlatformPath.blocked(
      'Hidden',
      rule: 'Computers expose no motion sensor to apps',
    ),
    AppPlatform.windows: const PlatformPath.blocked(
      'Hidden',
      rule: 'Computers expose no motion sensor to apps',
    ),
    AppPlatform.linux: const PlatformPath.blocked(
      'Hidden',
      rule: 'Computers expose no motion sensor to apps',
    ),
  }),
  ParityFeature(
    'trigger_phone_state',
    'Automations',
    'This phone\'s battery, charging, Wi-Fi, Bluetooth and Do Not Disturb',
    {
      AppPlatform.android: const PlatformPath.native('Phone sensors bridge'),
      AppPlatform.ios: const PlatformPath.open(
        'Hidden',
        plan:
            'An app intent the system automation app calls for charger, '
            'battery level, Wi-Fi, Bluetooth and Focus triggers, which sends '
            'the reading to the engine.',
      ),
      AppPlatform.macos: const PlatformPath.hub(_phoneSensorsHub),
      AppPlatform.windows: const PlatformPath.hub(_phoneSensorsHub),
      AppPlatform.linux: const PlatformPath.hub(_phoneSensorsHub),
    },
  ),
  ParityFeature(
    'trigger_other_apps',
    'Automations',
    'Other apps\' notifications, calls, media and the screen',
    {
      AppPlatform.android: const PlatformPath.native(
        'Notification listener and phone sensors',
      ),
      AppPlatform.ios: const PlatformPath.blocked(
        'Hidden: an Android phone in the same home can report them',
        rule:
            'iOS gives no app another app\'s notifications or media, the '
            'screen state, or the call state while it is not running',
      ),
      AppPlatform.macos: const PlatformPath.hub(_phoneSensorsHub),
      AppPlatform.windows: const PlatformPath.hub(_phoneSensorsHub),
      AppPlatform.linux: const PlatformPath.hub(_phoneSensorsHub),
    },
  ),
  ParityFeature('trigger_calendar', 'Automations', 'Calendar events', {
    AppPlatform.android: const PlatformPath.native('Calendar provider'),
    AppPlatform.ios: const PlatformPath.open(
      'Hidden',
      plan: 'The calendar store on the phone_actions channel in Swift.',
    ),
    AppPlatform.macos: const PlatformPath.open(
      'Hidden',
      plan: 'The calendar store on the phone_actions channel in Swift.',
    ),
    AppPlatform.windows: const PlatformPath.hub(_phoneSensorsHub),
    AppPlatform.linux: const PlatformPath.hub(_phoneSensorsHub),
  }),
  ParityFeature('webhooks', 'Automations', 'Webhook triggers', {
    AppPlatform.android: const PlatformPath.hub('The hub listens'),
    AppPlatform.ios: const PlatformPath.hub('The hub listens'),
    AppPlatform.macos: const PlatformPath.native('This computer listens'),
    AppPlatform.windows: const PlatformPath.native('This computer listens'),
    AppPlatform.linux: const PlatformPath.native('This computer listens'),
  }),
  ParityFeature(
    'phone_actions',
    'Automations',
    'Phone actions: speak, torch, vibrate, alarms, open an app',
    {
      AppPlatform.android: const PlatformPath.native('Phone actions bridge'),
      AppPlatform.ios: const PlatformPath.open(
        'Hidden',
        plan:
            'omniden/phone_actions in Swift for speak, vibrate, torch, '
            'sound, links, messages, and alarms and timers through the '
            'alarm framework. Ringer, Do Not Disturb, system volume and '
            'other apps\' media stay blocked: iOS has no API for them.',
      ),
      AppPlatform.macos: const PlatformPath.hub(
        'Sent to a phone in the same home',
      ),
      AppPlatform.windows: const PlatformPath.hub(
        'Sent to a phone in the same home',
      ),
      AppPlatform.linux: const PlatformPath.hub(
        'Sent to a phone in the same home',
      ),
    },
  ),

  // Widgets and quick controls.
  ParityFeature(
    'home_widget',
    'Widgets and quick controls',
    'Home screen widgets',
    {
      AppPlatform.android: const PlatformPath.native('App widgets'),
      AppPlatform.ios: const PlatformPath.native(
        'Widget extension, once a development team signs it',
      ),
      AppPlatform.macos: const PlatformPath.native(
        'Widget extension, in a release build signed with a team',
      ),
      AppPlatform.windows: const PlatformPath.open(
        'The Favourites screen',
        plan: 'A widgets-board card, which needs the app packaged as MSIX.',
      ),
      AppPlatform.linux: const PlatformPath.blocked(
        'The Favourites screen',
        rule: 'Linux desktops share no widget surface an app can add to',
      ),
    },
  ),
  ParityFeature(
    'quick_controls',
    'Widgets and quick controls',
    'Quick settings and control center controls',
    {
      AppPlatform.android: const PlatformPath.native(
        'Quick settings tiles and device controls',
      ),
      AppPlatform.ios: const PlatformPath.native(
        'Control widgets, iOS 18 and later',
      ),
      AppPlatform.macos: const PlatformPath.native(
        'Control widgets, macOS 26 and later',
      ),
      AppPlatform.windows: const PlatformPath.open(
        'The Favourites screen',
        plan: 'A notification-area icon with the favourites as a menu.',
      ),
      AppPlatform.linux: const PlatformPath.open(
        'The Favourites screen',
        plan: 'A status-notifier icon with the favourites as a menu.',
      ),
    },
  ),
  ParityFeature(
    'shortcuts',
    'Widgets and quick controls',
    'Running a scene from a shortcut',
    {
      AppPlatform.android: const PlatformPath.native(
        'Launcher shortcuts and the run tile',
      ),
      AppPlatform.ios: const PlatformPath.native('App intents'),
      AppPlatform.macos: const PlatformPath.native('App intents'),
      AppPlatform.windows: const PlatformPath.open(
        'Open the app',
        plan: 'Jump-list tasks that open an omniden:// run link.',
      ),
      AppPlatform.linux: const PlatformPath.open(
        'Open the app',
        plan: 'Desktop-entry actions that open an omniden:// run link.',
      ),
    },
  ),
  ParityFeature(
    'share_in',
    'Widgets and quick controls',
    'Sharing light codes into the app',
    {
      AppPlatform.android: const PlatformPath.native('Share target'),
      AppPlatform.ios: const PlatformPath.open(
        'Paste into Add',
        plan: 'A share extension that hands the text to Add.',
      ),
      AppPlatform.macos: const PlatformPath.open(
        'Paste into Add',
        plan: 'A share extension that hands the text to Add.',
      ),
      AppPlatform.windows: const PlatformPath.native('Paste into Add'),
      AppPlatform.linux: const PlatformPath.native('Paste into Add'),
    },
  ),

  // TV tools.
  ParityFeature(
    'tv_control',
    'TV tools',
    'Remote, apps, settings, system and screenshots',
    _everywhere('Engine ADB and TV links'),
  ),
  ParityFeature(
    'tv_files',
    'TV tools',
    'Installing apps, files both ways, app backups and the console',
    {
      AppPlatform.android: const PlatformPath.native(
        'In phone mode. Refused from a phone in hub mode',
      ),
      AppPlatform.ios: const PlatformPath.native(
        'In phone mode. Refused from a phone in hub mode',
      ),
      AppPlatform.macos: const PlatformPath.native('Engine ADB client'),
      AppPlatform.windows: const PlatformPath.native('Engine ADB client'),
      AppPlatform.linux: const PlatformPath.native('Engine ADB client'),
    },
  ),
  ParityFeature('tv_mirror', 'TV tools', 'Live screen mirror', {
    AppPlatform.android: const PlatformPath.native('Hardware video decoder'),
    AppPlatform.ios: const PlatformPath.open(
      'Screenshots that refresh',
      plan:
          'A hardware H.264 decoder on the omniden/mirror channel in Swift, '
          'shared with macOS.',
    ),
    AppPlatform.macos: const PlatformPath.open(
      'Screenshots that refresh, or omni mirror',
      plan:
          'A hardware H.264 decoder on the omniden/mirror channel in Swift, '
          'shared with iOS.',
    ),
    AppPlatform.windows: const PlatformPath.open(
      'Screenshots that refresh',
      plan: 'A decoder on omniden/mirror in the Windows runner.',
    ),
    AppPlatform.linux: const PlatformPath.open(
      'Screenshots that refresh',
      plan: 'A decoder on omniden/mirror in the Linux runner.',
    ),
  }),

  // Boards and serial.
  ParityFeature('board_flash', 'Boards and serial', 'Flashing a board on USB', {
    AppPlatform.android: const PlatformPath.native('USB host'),
    AppPlatform.ios: const PlatformPath.hub(
      'The board on the hub, the image sent with board.write',
    ),
    AppPlatform.macos: const PlatformPath.native('Native serial'),
    AppPlatform.windows: const PlatformPath.hub(
      'The board on a hub. No COM ports in the app yet',
      plan: _windowsSerialPlan,
    ),
    AppPlatform.linux: const PlatformPath.native('Native serial'),
  }),
  ParityFeature(
    'serial_monitor',
    'Boards and serial',
    'Serial terminal and board setup over USB',
    {
      AppPlatform.android: const PlatformPath.native(
        'USB host and Bluetooth serial',
      ),
      AppPlatform.ios: const PlatformPath.hub('The board on the hub'),
      AppPlatform.macos: const PlatformPath.native('Native serial'),
      AppPlatform.windows: const PlatformPath.hub(
        'The board on a hub. No COM ports in the app yet',
        plan: _windowsSerialPlan,
      ),
      AppPlatform.linux: const PlatformPath.native('Native serial'),
    },
  ),
  ParityFeature(
    'pico_drive',
    'Boards and serial',
    'Flashing a Pico by its drive',
    {
      AppPlatform.android: const PlatformPath.native('USB mass storage'),
      AppPlatform.ios: const PlatformPath.open(
        'Hidden',
        plan:
            'Save the .uf2 onto the BOOTSEL drive through the system file '
            'picker, which mounts USB drives.',
      ),
      AppPlatform.macos: const PlatformPath.open(
        'Copy the .uf2 by hand',
        plan: 'Find the mounted RPI-RP2 volume and copy the image onto it.',
      ),
      AppPlatform.windows: const PlatformPath.open(
        'Copy the .uf2 by hand',
        plan: 'Find the RPI-RP2 drive letter and copy the image onto it.',
      ),
      AppPlatform.linux: const PlatformPath.open(
        'Copy the .uf2 by hand',
        plan: 'Find the mounted RPI-RP2 volume and copy the image onto it.',
      ),
    },
  ),
  ParityFeature(
    'debug_probe',
    'Boards and serial',
    'Debugging a board through a probe',
    {
      for (final p in [AppPlatform.android, AppPlatform.ios])
        p: const PlatformPath.open(
          'Debugging a board comes with probe targets',
          plan:
              'Probe targets on a computer or the hub, with this device as '
              'the hub\'s screen, phase 9 of the maker engine design.',
        ),
      for (final p in [
        AppPlatform.macos,
        AppPlatform.windows,
        AppPlatform.linux,
      ])
        p: const PlatformPath.open(
          'Debugging a board comes with probe targets',
          plan:
              'Probe targets through OpenOCD and SWD or JTAG, phase 9 of the '
              'maker engine design.',
        ),
    },
  ),
  ParityFeature(
    'board_network',
    'Boards and serial',
    'Boards on Wi-Fi: hellos, peripherals, updates',
    {
      AppPlatform.android: const PlatformPath.native('Engine sockets'),
      AppPlatform.ios: const PlatformPath.hub(
        'Hellos are broadcasts, so the hub hears them',
      ),
      AppPlatform.macos: const PlatformPath.native('Engine sockets'),
      AppPlatform.windows: const PlatformPath.native('Engine sockets'),
      AppPlatform.linux: const PlatformPath.native('Engine sockets'),
    },
  ),

  // Maker tools.
  ParityFeature(
    'net_scanner',
    'Maker tools',
    'Network scanner, ping and speed',
    {
      AppPlatform.android: const PlatformPath.native('No MAC addresses'),
      AppPlatform.ios: const PlatformPath.native('No MAC addresses or ping'),
      AppPlatform.macos: const PlatformPath.native('Engine and system tools'),
      AppPlatform.windows: const PlatformPath.native('Engine and system tools'),
      AppPlatform.linux: const PlatformPath.native('Engine and system tools'),
    },
  ),
  ParityFeature('wifi_scan', 'Maker tools', 'Wi-Fi networks and channels', {
    AppPlatform.android: const PlatformPath.native('Wi-Fi scan bridge'),
    AppPlatform.ios: const PlatformPath.blocked(
      'Says iOS has no Wi-Fi list',
      rule:
          'iOS gives apps no list of nearby networks: the hotspot helper '
          'that can see them is reserved for hotspot apps',
    ),
    AppPlatform.macos: const PlatformPath.native('System profiler'),
    AppPlatform.windows: const PlatformPath.native('netsh'),
    AppPlatform.linux: const PlatformPath.native('nmcli'),
  }),
  ParityFeature(
    'calculators',
    'Maker tools',
    'Calculators, samples and pinouts',
    _everywhere('In the app'),
  ),

  // Learn, simulator and workbench.
  ParityFeature(
    'lessons',
    'Learn, simulator and workbench',
    'Lessons, diagrams and quizzes',
    _everywhere('In the app'),
  ),
  ParityFeature(
    'simulate',
    'Learn, simulator and workbench',
    'Simulating shipped code, the workbench and instruments',
    _everywhere('Dart simulator'),
  ),
  ParityFeature(
    'edit_interpret',
    'Learn, simulator and workbench',
    'Editing code and running it offline',
    _everywhere('Dart interpreter'),
  ),
  ParityFeature(
    'edit_compile',
    'Learn, simulator and workbench',
    'Compiling edited code exactly',
    {
      AppPlatform.android: const PlatformPath.open(
        'The interpreter runs it',
        plan:
            'A compile command on the hub that runs arduino-cli there and '
            'returns the image, phase 6 of the learn design.',
      ),
      AppPlatform.ios: const PlatformPath.open(
        'The interpreter runs it',
        plan:
            'A compile command on the hub that runs arduino-cli there and '
            'returns the image, phase 6 of the learn design.',
      ),
      AppPlatform.macos: const PlatformPath.native('arduino-cli'),
      AppPlatform.windows: const PlatformPath.native('arduino-cli'),
      AppPlatform.linux: const PlatformPath.native('arduino-cli'),
    },
  ),
  ParityFeature(
    'build_on_board',
    'Learn, simulator and workbench',
    'A lesson\'s build step on the real board',
    {
      AppPlatform.android: const PlatformPath.native('USB host'),
      AppPlatform.ios: const PlatformPath.hub('The board on the hub'),
      AppPlatform.macos: const PlatformPath.native('Native serial'),
      AppPlatform.windows: const PlatformPath.hub(
        'The board on a hub. No COM ports in the app yet',
        plan: _windowsSerialPlan,
      ),
      AppPlatform.linux: const PlatformPath.native('Native serial'),
    },
  ),
  ParityFeature(
    'projects',
    'Learn, simulator and workbench',
    'Projects: plan, parts, code versions, tasks, log, export',
    _everywhere('Engine projects and My parts'),
  ),
  ParityFeature(
    'project_photos',
    'Learn, simulator and workbench',
    'Photos in a project\'s build log',
    {
      AppPlatform.android: const PlatformPath.native(
        'The photo picker. HEIC turned into JPEG by the system decoder',
      ),
      AppPlatform.ios: const PlatformPath.native(
        'The photo picker. HEIC turned into JPEG by the system decoder',
      ),
      AppPlatform.macos: const PlatformPath.native(
        'Pick a file. HEIC turned into JPEG by sips',
      ),
      AppPlatform.windows: const PlatformPath.native(
        'Pick a file. HEIC is refused with a message: no HEIC decoder',
      ),
      AppPlatform.linux: const PlatformPath.native(
        'Pick a file. HEIC is refused with a message: no HEIC decoder',
      ),
    },
  ),
  ParityFeature(
    'project_board_tests',
    'Learn, simulator and workbench',
    'A project\'s tests on the real board',
    {
      AppPlatform.android: const PlatformPath.native('USB host'),
      AppPlatform.ios: const PlatformPath.hub('The board on the hub'),
      AppPlatform.macos: const PlatformPath.native('Native serial'),
      AppPlatform.windows: const PlatformPath.hub(
        'The board on a hub. No COM ports in the app yet',
        plan: _windowsSerialPlan,
      ),
      AppPlatform.linux: const PlatformPath.native('Native serial'),
    },
  ),
  ParityFeature(
    'project_share',
    'Learn, simulator and workbench',
    'Sharing a project as a zip',
    {
      AppPlatform.android: const PlatformPath.native('Share sheet or save'),
      AppPlatform.ios: const PlatformPath.native('Share sheet or Files'),
      AppPlatform.macos: const PlatformPath.native('Save'),
      AppPlatform.windows: const PlatformPath.native('Save'),
      AppPlatform.linux: const PlatformPath.native('Save'),
    },
  ),

  // Backup.
  ParityFeature(
    'backup_share',
    'Backup',
    'Backing up and restoring by file',
    _everywhere('Engine export, shared or saved'),
  ),
  ParityFeature('backup_folder', 'Backup', 'Backups kept in a folder', {
    AppPlatform.android: const PlatformPath.native('Download/OmniDen'),
    AppPlatform.ios: const PlatformPath.native(
      'The app\'s folder in the Files app',
    ),
    AppPlatform.macos: const PlatformPath.native('A folder you pick'),
    AppPlatform.windows: const PlatformPath.native('A folder you pick'),
    AppPlatform.linux: const PlatformPath.native('A folder you pick'),
  }),

  // Hub.
  ParityFeature('hub_client', 'Hub', 'Using a hub from this device', {
    AppPlatform.android: const PlatformPath.native('SSH, in the service'),
    AppPlatform.ios: const PlatformPath.native('SSH, while the app is open'),
    AppPlatform.macos: const PlatformPath.native('SSH, in the app'),
    AppPlatform.windows: const PlatformPath.native('SSH, in the app'),
    AppPlatform.linux: const PlatformPath.native('SSH, in the app'),
  }),
  ParityFeature('hub_server', 'Hub', 'Being the hub', {
    AppPlatform.android: const PlatformPath.blocked(
      'Runs its own home instead',
      rule:
          'A phone never listens for other devices (the hub design rejects '
          'phone-to-phone links)',
    ),
    AppPlatform.ios: const PlatformPath.blocked(
      'Uses a hub instead',
      rule: _closedRule,
    ),
    AppPlatform.macos: const PlatformPath.native('omni hub, a launch agent'),
    AppPlatform.windows: const PlatformPath.open(
      'Use a hub on another computer',
      plan:
          'Run the Linux hub inside the Linux subsystem for Windows. The '
          'Windows build cannot serve the hub itself: Dart has no Unix '
          'domain sockets on Windows, and the hub opens no network port.',
    ),
    AppPlatform.linux: const PlatformPath.native('omni hub, a user service'),
  }),

  // Agents.
  ParityFeature('agents', 'Agents', 'Agents over MCP and the omni CLI', {
    AppPlatform.android: const PlatformPath.native('omni --phone over adb'),
    AppPlatform.ios: const PlatformPath.hub('An agent on the hub computer'),
    AppPlatform.macos: const PlatformPath.native('omni mcp'),
    AppPlatform.windows: const PlatformPath.native(
      'omni mcp on its own engine, no hub',
    ),
    AppPlatform.linux: const PlatformPath.native('omni mcp'),
  }),

  // Notifications and voice.
  ParityFeature(
    'notify',
    'Notifications and voice',
    'Notifications and questions from automations',
    {
      AppPlatform.android: const PlatformPath.native(
        'Notification channels, with the app closed',
      ),
      AppPlatform.ios: const PlatformPath.native(
        'Local notifications while the app runs',
      ),
      AppPlatform.macos: const PlatformPath.native(
        'Local notifications while the app runs',
      ),
      AppPlatform.windows: const PlatformPath.open(
        'Not shown here. Other devices in the home show them',
        plan: 'Toast notifications from the Windows runner on omniden/notify.',
      ),
      AppPlatform.linux: const PlatformPath.native(
        'Desktop notifications while the app runs',
      ),
    },
  ),
  ParityFeature(
    'notify_closed',
    'Notifications and voice',
    'Notifications with the app closed',
    {
      AppPlatform.android: const PlatformPath.native('Foreground service'),
      AppPlatform.ios: const PlatformPath.open(
        'Questions still waiting show when the app opens',
        plan:
            'Push from the hub through the platform push service, which '
            'needs a push key from the developer account.',
      ),
      AppPlatform.macos: const PlatformPath.hub(
        'omni hub on this computer keeps running',
      ),
      AppPlatform.windows: const PlatformPath.open(
        'Not shown here. Other devices in the home show them',
        plan: 'Toasts from a background task, once toasts land.',
      ),
      AppPlatform.linux: const PlatformPath.hub(
        'omni hub on this computer keeps running',
      ),
    },
  ),
  ParityFeature('speak', 'Notifications and voice', 'Speaking on a speaker', {
    AppPlatform.android: const PlatformPath.native('Text to speech'),
    AppPlatform.ios: const PlatformPath.hub('The hub\'s speech'),
    AppPlatform.macos: const PlatformPath.native('say'),
    AppPlatform.windows: const PlatformPath.hub(
      'The hub\'s speech',
      plan: 'The system speech engine through a PowerShell script.',
    ),
    AppPlatform.linux: const PlatformPath.native('espeak-ng'),
  }),
  ParityFeature(
    'voice_commands',
    'Notifications and voice',
    'Spoken commands',
    {
      for (final p in _all)
        p: const PlatformPath.open(
          'Not built anywhere',
          plan:
              'Assistant app actions on Android and app intents on iOS and '
              'macOS that call the same commands as the app.',
        ),
    },
  ),

  // Updates.
  ParityFeature('app_update', 'Updates', 'Updating the app', {
    AppPlatform.android: const PlatformPath.native(
      'Downloads and installs the release',
    ),
    AppPlatform.ios: const PlatformPath.blocked(
      'Opens the release page',
      rule:
          'iOS installs apps only from the store, a beta channel or device '
          'management, and an app may not download code to run',
    ),
    AppPlatform.macos: const PlatformPath.open(
      'Opens the release page',
      plan: 'Download the signed zip and replace the app bundle in place.',
    ),
    AppPlatform.windows: const PlatformPath.open(
      'Opens the release page',
      plan: 'Download the release and run its installer.',
    ),
    AppPlatform.linux: const PlatformPath.open(
      'Opens the release page',
      plan: 'Download the release bundle and unpack it over this one.',
    ),
  }),
  ParityFeature('hub_update', 'Updates', 'Updating the hub', {
    AppPlatform.android: const PlatformPath.hub('omni hub update on the hub'),
    AppPlatform.ios: const PlatformPath.hub('omni hub update on the hub'),
    AppPlatform.macos: const PlatformPath.native('omni hub update'),
    AppPlatform.windows: const PlatformPath.hub('omni hub update on the hub'),
    AppPlatform.linux: const PlatformPath.native('omni hub update'),
  }),
]);

/// The feature named [id]. Throws [ArgumentError] for an unknown one.
ParityFeature parityFeature(String id) => platformParity.firstWhere(
  (f) => f.id == id,
  orElse: () => throw ArgumentError.value(id, 'id', 'no such feature'),
);

/// What is wrong with [features]: a platform missing, a blocked path
/// without its rule, an open one without its plan, an id used twice, an
/// area the doc does not show. Empty when every feature has a path or a
/// recorded reason on every platform.
List<String> parityProblems([List<ParityFeature>? features]) {
  final list = features ?? platformParity;
  final problems = <String>[];
  final seen = <String>{};
  for (final f in list) {
    if (!seen.add(f.id)) problems.add('${f.id} is listed twice');
    if (!parityAreas.contains(f.area)) {
      problems.add('${f.id} is in ${f.area}, which is not an area');
    }
    for (final p in AppPlatform.values) {
      final path = f.on[p];
      if (path == null) {
        problems.add('${f.id} has no path or reason on ${p.label}');
        continue;
      }
      if (path.how.trim().isEmpty) {
        problems.add('${f.id} on ${p.label} says nothing');
      }
      if (path.kind == PathKind.blocked && (path.rule ?? '').trim().isEmpty) {
        problems.add('${f.id} on ${p.label} is blocked by no rule');
      }
      if (path.kind == PathKind.open && (path.plan ?? '').trim().isEmpty) {
        problems.add('${f.id} on ${p.label} is open with no plan');
      }
    }
  }
  return problems;
}
