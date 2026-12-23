# Doing Everything from Every Device

> Status: building, 2026-12-16. The matrix below is generated from `packages/omniden_engine/lib/src/platform/platform_parity.dart`, the one source. Run `dart run tool/platform_parity_doc.dart` in the engine after changing it, and `platform_parity_test.dart` fails until the doc matches.

## Problem

Omni Den is built for Android, iOS, macOS, Windows and Linux, but it was designed as an Android app. The engine runs in an Android foreground service with about thirty Kotlin bridges beside it, and every other platform ran the engine inside the app while it was open, with every extra switched off. An iOS phone could not use the hub at all, so it could not run automations with the app closed, flash a board, read a serial port, show a notification or read an NFC tag. A Mac had native serial in the engine and still hid every USB board option. The hub itself refused to start anywhere but macOS.

People use whichever device is in their hand. Anything the app can do should be doable from each of them, natively where the platform allows it, through the hub where the device lacks the hardware or the background time, and refused only where a platform rule forbids it, with the rule named.

## Requirements

1. Every feature has a path on every platform, or a recorded reason, and a test fails when one has neither.
2. A device without the hardware or the background time for a feature still does it through the hub, which runs on a computer at home.
3. A block names the platform rule behind it and says what the app shows instead.
4. Nothing new listens on the network, and a phone key on the hub still cannot read or write a file on the hub computer.

## How a feature reaches a device

```mermaid
flowchart LR
  subgraph device["The device in your hand"]
    app["Omni Den app"]
    native["Its own radios, ports and sensors"]
  end
  subgraph hubpc["Hub computer at home"]
    hub["omni hub, the home's engine"]
    usb["USB boards, multicast, speech"]
  end
  board["Omni Den board on Wi-Fi"]
  devices["Lights, plugs, TVs"]
  app -- "native" --> native
  app -- "hub mode, SSH" --> hub
  hub --> usb
  hub --> devices
  app -- "board capability" --> board
  native --> devices
  classDef new fill:#bbdefb,stroke:#1565c0,color:#0d47a1,stroke-width:2px
  class hub new
```

Each cell of the matrix is one of five paths:

- **Native.** The device does it itself, in the engine (pure Dart sockets, ADB, TLS, the flasher) or through a platform channel.
- **Hub.** The hub computer does it, and the device is its screen. Hub mode now runs on every platform: the SSH client and the hub client were already pure Dart, so the in-app runtime opens a hub client instead of an engine when the home runs on a computer.
- **Board.** An Omni Den board on the network does it, such as sending IR from its LED.
- **Blocked.** A platform rule forbids it. The cell says what shows instead, and the table of every path that is not native names the rule.
- **Gap.** Not built on that platform yet. The same table says how it closes.

## The matrix

<!-- platform-parity:start -->

### Device control

| Feature | Android | iOS | macOS | Windows | Linux |
| --- | --- | --- | --- | --- | --- |
| Devices over UDP and TCP sockets | Native. Engine sockets | Native. Engine sockets | Native. Engine sockets | Native. Engine sockets | Native. Engine sockets |
| Devices over HTTP and WebSocket | Native. Engine HTTP client | Native. Engine HTTP client | Native. Engine HTTP client | Native. Engine HTTP client | Native. Engine HTTP client |
| Devices over MQTT | Native. Engine MQTT client | Native. Engine MQTT client | Native. Engine MQTT client | Native. Engine MQTT client | Native. Engine MQTT client |
| Tuya devices on the LAN | Native. Engine Tuya channel | Native. Engine Tuya channel | Native. Engine Tuya channel | Native. Engine Tuya channel | Native. Engine Tuya channel |
| Tuya devices through their cloud | Native. Engine cloud client | Native. Engine cloud client | Native. Engine cloud client | Native. Engine cloud client | Native. Engine cloud client |
| Android TVs and phones over ADB, with Wireless Debugging pairing | Native. Engine ADB client, TLS and pairing in Dart | Native. Engine ADB client, TLS and pairing in Dart | Native. Engine ADB client, TLS and pairing in Dart | Native. Engine ADB client, TLS and pairing in Dart | Native. Engine ADB client, TLS and pairing in Dart |
| TVs over their remote protocols | Native. Engine TV links | Native. Engine TV links | Native. Engine TV links | Native. Engine TV links | Native. Engine TV links |
| Wake-on-LAN and broadcasts | Native. Engine sockets, with a multicast lock | Hub. Through the hub until the multicast entitlement is granted | Native. Engine sockets | Native. Engine sockets | Native. Engine sockets |
| Bluetooth LE scanning | Native. Bluetooth LE plugin | Native. Bluetooth LE plugin | Native. Bluetooth LE plugin | Native. Bluetooth LE plugin | Gap. Not shown: the plugin has no Linux backend |
| Sending IR codes | Native. The phone's IR blaster, or a board | Board. A board with an IR LED, or a phone with a blaster | Board. A board with an IR LED | Board. A board with an IR LED | Board. A board with an IR LED |

### Adding and pairing

| Feature | Android | iOS | macOS | Windows | Linux |
| --- | --- | --- | --- | --- | --- |
| Finding devices to add | Native. mDNS, SSDP and Tuya scans | Hub. The hub scans until the multicast entitlement is granted | Native. mDNS, SSDP and Tuya scans | Native. mDNS, SSDP and Tuya scans | Native. mDNS, SSDP and Tuya scans |
| Adding by hand, guided steps and pairing | Native. Engine add and pair commands | Native. Engine add and pair commands | Native. Engine add and pair commands | Native. Engine add and pair commands | Native. Engine add and pair commands |
| Writing NFC tags | Native. Reader mode | Native. Reader session, once NFC tag reading is enabled for the app | Gap. Hidden: write tags from a phone | Gap. Hidden: write tags from a phone | Gap. Hidden: write tags from a phone |

### Automations

| Feature | Android | iOS | macOS | Windows | Linux |
| --- | --- | --- | --- | --- | --- |
| Making and editing automations and scenes | Native. Engine rule commands | Native. Engine rule commands | Native. Engine rule commands | Native. Engine rule commands | Native. Engine rule commands |
| Automations running with the app closed | Native. Foreground service | Hub. The hub runs them. In-app, only while open | Hub. omni hub on this or another computer | Hub. A hub on another computer | Hub. omni hub on this or another computer |
| Time, sun, device and variable triggers | Native. Engine flow engine | Native. Engine flow engine | Native. Engine flow engine | Native. Engine flow engine | Native. Engine flow engine |
| Someone home, by their phone on the Wi-Fi | Native. Engine presence | Native. Engine presence | Native. Engine presence | Native. Engine presence | Native. Engine presence |
| Arriving at and leaving a place | Native. Geofences | Native. Region monitoring, 20 places | Hub. From a phone in the same home: its readings reach the engine this device shows | Hub. From a phone in the same home: its readings reach the engine this device shows | Hub. From a phone in the same home: its readings reach the engine this device shows |
| Scanning an NFC tag | Native. Reader mode, and tags scanned with the app closed | Native. Reader session while the app is open | Hub. From a phone in the same home: its readings reach the engine this device shows | Hub. From a phone in the same home: its readings reach the engine this device shows | Hub. From a phone in the same home: its readings reach the engine this device shows |
| Shaking the phone | Native. Motion sensor | Gap. Hidden | Blocked. Hidden | Blocked. Hidden | Blocked. Hidden |
| This phone's battery, charging, Wi-Fi, Bluetooth and Do Not Disturb | Native. Phone sensors bridge | Gap. Hidden | Hub. From a phone in the same home: its readings reach the engine this device shows | Hub. From a phone in the same home: its readings reach the engine this device shows | Hub. From a phone in the same home: its readings reach the engine this device shows |
| Other apps' notifications, calls, media and the screen | Native. Notification listener and phone sensors | Blocked. Hidden: an Android phone in the same home can report them | Hub. From a phone in the same home: its readings reach the engine this device shows | Hub. From a phone in the same home: its readings reach the engine this device shows | Hub. From a phone in the same home: its readings reach the engine this device shows |
| Calendar events | Native. Calendar provider | Gap. Hidden | Gap. Hidden | Hub. From a phone in the same home: its readings reach the engine this device shows | Hub. From a phone in the same home: its readings reach the engine this device shows |
| Webhook triggers | Hub. The hub listens | Hub. The hub listens | Native. This computer listens | Native. This computer listens | Native. This computer listens |
| Phone actions: speak, torch, vibrate, alarms, open an app | Native. Phone actions bridge | Gap. Hidden | Hub. Sent to a phone in the same home | Hub. Sent to a phone in the same home | Hub. Sent to a phone in the same home |

### Widgets and quick controls

| Feature | Android | iOS | macOS | Windows | Linux |
| --- | --- | --- | --- | --- | --- |
| Home screen widgets | Native. App widgets | Native. Widget extension, once a development team signs it | Native. Widget extension, in a release build signed with a team | Gap. The Favourites screen | Blocked. The Favourites screen |
| Quick settings and control center controls | Native. Quick settings tiles and device controls | Native. Control widgets, iOS 18 and later | Native. Control widgets, macOS 26 and later | Gap. The Favourites screen | Gap. The Favourites screen |
| Running a scene from a shortcut | Native. Launcher shortcuts and the run tile | Native. App intents | Native. App intents | Gap. Open the app | Gap. Open the app |
| Sharing light codes into the app | Native. Share target | Gap. Paste into Add | Gap. Paste into Add | Native. Paste into Add | Native. Paste into Add |

### TV tools

| Feature | Android | iOS | macOS | Windows | Linux |
| --- | --- | --- | --- | --- | --- |
| Remote, apps, settings, system and screenshots | Native. Engine ADB and TV links | Native. Engine ADB and TV links | Native. Engine ADB and TV links | Native. Engine ADB and TV links | Native. Engine ADB and TV links |
| Installing apps, files both ways, app backups and the console | Native. In phone mode. Refused from a phone in hub mode | Native. In phone mode. Refused from a phone in hub mode | Native. Engine ADB client | Native. Engine ADB client | Native. Engine ADB client |
| Live screen mirror | Native. Hardware video decoder | Gap. Screenshots that refresh | Gap. Screenshots that refresh, or omni mirror | Gap. Screenshots that refresh | Gap. Screenshots that refresh |

### Boards and serial

| Feature | Android | iOS | macOS | Windows | Linux |
| --- | --- | --- | --- | --- | --- |
| Flashing a board on USB | Native. USB host | Hub. The board on the hub, the image sent with board.write | Native. Native serial | Hub. The board on a hub. No COM ports in the app yet | Native. Native serial |
| Serial terminal and board setup over USB | Native. USB host and Bluetooth serial | Hub. The board on the hub | Native. Native serial | Hub. The board on a hub. No COM ports in the app yet | Native. Native serial |
| Flashing a Pico by its drive | Native. USB mass storage | Gap. Hidden | Gap. Copy the .uf2 by hand | Gap. Copy the .uf2 by hand | Gap. Copy the .uf2 by hand |
| Debugging a board through a probe | Gap. Debugging a board comes with probe targets | Gap. Debugging a board comes with probe targets | Gap. Debugging a board comes with probe targets | Gap. Debugging a board comes with probe targets | Gap. Debugging a board comes with probe targets |
| Boards on Wi-Fi: hellos, peripherals, updates | Native. Engine sockets | Hub. Hellos are broadcasts, so the hub hears them | Native. Engine sockets | Native. Engine sockets | Native. Engine sockets |

### Maker tools

| Feature | Android | iOS | macOS | Windows | Linux |
| --- | --- | --- | --- | --- | --- |
| Network scanner, ping and speed | Native. No MAC addresses | Native. No MAC addresses or ping | Native. Engine and system tools | Native. Engine and system tools | Native. Engine and system tools |
| Wi-Fi networks and channels | Native. Wi-Fi scan bridge | Blocked. Says iOS has no Wi-Fi list | Native. System profiler | Native. netsh | Native. nmcli |
| Calculators, samples and pinouts | Native. In the app | Native. In the app | Native. In the app | Native. In the app | Native. In the app |

### Learn, simulator and workbench

| Feature | Android | iOS | macOS | Windows | Linux |
| --- | --- | --- | --- | --- | --- |
| Lessons, diagrams and quizzes | Native. In the app | Native. In the app | Native. In the app | Native. In the app | Native. In the app |
| Simulating shipped code, the workbench and instruments | Native. Dart simulator | Native. Dart simulator | Native. Dart simulator | Native. Dart simulator | Native. Dart simulator |
| Editing code and running it offline | Native. Dart interpreter | Native. Dart interpreter | Native. Dart interpreter | Native. Dart interpreter | Native. Dart interpreter |
| Compiling edited code exactly | Gap. The interpreter runs it | Gap. The interpreter runs it | Native. arduino-cli | Native. arduino-cli | Native. arduino-cli |
| A lesson's build step on the real board | Native. USB host | Hub. The board on the hub | Native. Native serial | Hub. The board on a hub. No COM ports in the app yet | Native. Native serial |
| Projects: plan, parts, code versions, tasks, log, export | Native. Engine projects and My parts | Native. Engine projects and My parts | Native. Engine projects and My parts | Native. Engine projects and My parts | Native. Engine projects and My parts |
| Photos in a project's build log | Native. The photo picker. HEIC turned into JPEG by the system decoder | Native. The photo picker. HEIC turned into JPEG by the system decoder | Native. Pick a file. HEIC turned into JPEG by sips | Native. Pick a file. HEIC is refused with a message: no HEIC decoder | Native. Pick a file. HEIC is refused with a message: no HEIC decoder |
| A project's tests on the real board | Native. USB host | Hub. The board on the hub | Native. Native serial | Hub. The board on a hub. No COM ports in the app yet | Native. Native serial |
| Sharing a project as a zip | Native. Share sheet or save | Native. Share sheet or Files | Native. Save | Native. Save | Native. Save |

### Backup

| Feature | Android | iOS | macOS | Windows | Linux |
| --- | --- | --- | --- | --- | --- |
| Backing up and restoring by file | Native. Engine export, shared or saved | Native. Engine export, shared or saved | Native. Engine export, shared or saved | Native. Engine export, shared or saved | Native. Engine export, shared or saved |
| Backups kept in a folder | Native. Download/OmniDen | Native. The app's folder in the Files app | Native. A folder you pick | Native. A folder you pick | Native. A folder you pick |

### Hub

| Feature | Android | iOS | macOS | Windows | Linux |
| --- | --- | --- | --- | --- | --- |
| Using a hub from this device | Native. SSH, in the service | Native. SSH, while the app is open | Native. SSH, in the app | Native. SSH, in the app | Native. SSH, in the app |
| Being the hub | Blocked. Runs its own home instead | Blocked. Uses a hub instead | Native. omni hub, a launch agent | Gap. Use a hub on another computer | Native. omni hub, a user service |

### Agents

| Feature | Android | iOS | macOS | Windows | Linux |
| --- | --- | --- | --- | --- | --- |
| Agents over MCP and the omni CLI | Native. omni --phone over adb | Hub. An agent on the hub computer | Native. omni mcp | Native. omni mcp on its own engine, no hub | Native. omni mcp |

### Notifications and voice

| Feature | Android | iOS | macOS | Windows | Linux |
| --- | --- | --- | --- | --- | --- |
| Notifications and questions from automations | Native. Notification channels, with the app closed | Native. Local notifications while the app runs | Native. Local notifications while the app runs | Gap. Not shown here. Other devices in the home show them | Native. Desktop notifications while the app runs |
| Notifications with the app closed | Native. Foreground service | Gap. Questions still waiting show when the app opens | Hub. omni hub on this computer keeps running | Gap. Not shown here. Other devices in the home show them | Hub. omni hub on this computer keeps running |
| Speaking on a speaker | Native. Text to speech | Hub. The hub's speech | Native. say | Hub. The hub's speech | Native. espeak-ng |
| Spoken commands | Gap. Not built anywhere | Gap. Not built anywhere | Gap. Not built anywhere | Gap. Not built anywhere | Gap. Not built anywhere |

### Updates

| Feature | Android | iOS | macOS | Windows | Linux |
| --- | --- | --- | --- | --- | --- |
| Updating the app | Native. Downloads and installs the release | Blocked. Opens the release page | Gap. Opens the release page | Gap. Opens the release page | Gap. Opens the release page |
| Updating the hub | Hub. omni hub update on the hub | Hub. omni hub update on the hub | Native. omni hub update | Hub. omni hub update on the hub | Native. omni hub update |

### Every path that is not native

| Feature | Platform | Path | Detail |
| --- | --- | --- | --- |
| Wake-on-LAN and broadcasts | iOS | Hub | Through the hub until the multicast entitlement is granted |
| Bluetooth LE scanning | Linux | Gap | Plan: A BLE radio over the Linux Bluetooth daemon's D-Bus interface behind the same BleRadio the scanner uses. Shows: Not shown: the plugin has no Linux backend |
| Sending IR codes | iOS | Board | A board with an IR LED, or a phone with a blaster |
| Sending IR codes | macOS | Board | A board with an IR LED |
| Sending IR codes | Windows | Board | A board with an IR LED |
| Sending IR codes | Linux | Board | A board with an IR LED |
| Finding devices to add | iOS | Hub | The hub scans until the multicast entitlement is granted |
| Writing NFC tags | macOS | Gap | Plan: USB smart-card NFC readers through the PC/SC interface. Shows: Hidden: write tags from a phone |
| Writing NFC tags | Windows | Gap | Plan: USB smart-card NFC readers through the PC/SC interface. Shows: Hidden: write tags from a phone |
| Writing NFC tags | Linux | Gap | Plan: USB smart-card NFC readers through the PC/SC interface. Shows: Hidden: write tags from a phone |
| Automations running with the app closed | iOS | Hub | The hub runs them. In-app, only while open |
| Automations running with the app closed | macOS | Hub | omni hub on this or another computer |
| Automations running with the app closed | Windows | Hub | A hub on another computer |
| Automations running with the app closed | Linux | Hub | omni hub on this or another computer |
| Arriving at and leaving a place | macOS | Hub | From a phone in the same home: its readings reach the engine this device shows |
| Arriving at and leaving a place | Windows | Hub | From a phone in the same home: its readings reach the engine this device shows |
| Arriving at and leaving a place | Linux | Hub | From a phone in the same home: its readings reach the engine this device shows |
| Scanning an NFC tag | macOS | Hub | From a phone in the same home: its readings reach the engine this device shows |
| Scanning an NFC tag | Windows | Hub | From a phone in the same home: its readings reach the engine this device shows |
| Scanning an NFC tag | Linux | Hub | From a phone in the same home: its readings reach the engine this device shows |
| Shaking the phone | iOS | Gap | Plan: The motion sensor on omniden/phone_sensors while the app is open, and the system's back-tap automation calling an app intent. Shows: Hidden |
| Shaking the phone | macOS | Blocked | Rule: Computers expose no motion sensor to apps. Shows: Hidden |
| Shaking the phone | Windows | Blocked | Rule: Computers expose no motion sensor to apps. Shows: Hidden |
| Shaking the phone | Linux | Blocked | Rule: Computers expose no motion sensor to apps. Shows: Hidden |
| This phone's battery, charging, Wi-Fi, Bluetooth and Do Not Disturb | iOS | Gap | Plan: An app intent the system automation app calls for charger, battery level, Wi-Fi, Bluetooth and Focus triggers, which sends the reading to the engine. Shows: Hidden |
| This phone's battery, charging, Wi-Fi, Bluetooth and Do Not Disturb | macOS | Hub | From a phone in the same home: its readings reach the engine this device shows |
| This phone's battery, charging, Wi-Fi, Bluetooth and Do Not Disturb | Windows | Hub | From a phone in the same home: its readings reach the engine this device shows |
| This phone's battery, charging, Wi-Fi, Bluetooth and Do Not Disturb | Linux | Hub | From a phone in the same home: its readings reach the engine this device shows |
| Other apps' notifications, calls, media and the screen | iOS | Blocked | Rule: iOS gives no app another app's notifications or media, the screen state, or the call state while it is not running. Shows: Hidden: an Android phone in the same home can report them |
| Other apps' notifications, calls, media and the screen | macOS | Hub | From a phone in the same home: its readings reach the engine this device shows |
| Other apps' notifications, calls, media and the screen | Windows | Hub | From a phone in the same home: its readings reach the engine this device shows |
| Other apps' notifications, calls, media and the screen | Linux | Hub | From a phone in the same home: its readings reach the engine this device shows |
| Calendar events | iOS | Gap | Plan: The calendar store on the phone_actions channel in Swift. Shows: Hidden |
| Calendar events | macOS | Gap | Plan: The calendar store on the phone_actions channel in Swift. Shows: Hidden |
| Calendar events | Windows | Hub | From a phone in the same home: its readings reach the engine this device shows |
| Calendar events | Linux | Hub | From a phone in the same home: its readings reach the engine this device shows |
| Webhook triggers | Android | Hub | The hub listens |
| Webhook triggers | iOS | Hub | The hub listens |
| Phone actions: speak, torch, vibrate, alarms, open an app | iOS | Gap | Plan: omniden/phone_actions in Swift for speak, vibrate, torch, sound, links, messages, and alarms and timers through the alarm framework. Ringer, Do Not Disturb, system volume and other apps' media stay blocked: iOS has no API for them. Shows: Hidden |
| Phone actions: speak, torch, vibrate, alarms, open an app | macOS | Hub | Sent to a phone in the same home |
| Phone actions: speak, torch, vibrate, alarms, open an app | Windows | Hub | Sent to a phone in the same home |
| Phone actions: speak, torch, vibrate, alarms, open an app | Linux | Hub | Sent to a phone in the same home |
| Home screen widgets | Windows | Gap | Plan: A widgets-board card, which needs the app packaged as MSIX. Shows: The Favourites screen |
| Home screen widgets | Linux | Blocked | Rule: Linux desktops share no widget surface an app can add to. Shows: The Favourites screen |
| Quick settings and control center controls | Windows | Gap | Plan: A notification-area icon with the favourites as a menu. Shows: The Favourites screen |
| Quick settings and control center controls | Linux | Gap | Plan: A status-notifier icon with the favourites as a menu. Shows: The Favourites screen |
| Running a scene from a shortcut | Windows | Gap | Plan: Jump-list tasks that open an omniden:// run link. Shows: Open the app |
| Running a scene from a shortcut | Linux | Gap | Plan: Desktop-entry actions that open an omniden:// run link. Shows: Open the app |
| Sharing light codes into the app | iOS | Gap | Plan: A share extension that hands the text to Add. Shows: Paste into Add |
| Sharing light codes into the app | macOS | Gap | Plan: A share extension that hands the text to Add. Shows: Paste into Add |
| Live screen mirror | iOS | Gap | Plan: A hardware H.264 decoder on the omniden/mirror channel in Swift, shared with macOS. Shows: Screenshots that refresh |
| Live screen mirror | macOS | Gap | Plan: A hardware H.264 decoder on the omniden/mirror channel in Swift, shared with iOS. Shows: Screenshots that refresh, or omni mirror |
| Live screen mirror | Windows | Gap | Plan: A decoder on omniden/mirror in the Windows runner. Shows: Screenshots that refresh |
| Live screen mirror | Linux | Gap | Plan: A decoder on omniden/mirror in the Linux runner. Shows: Screenshots that refresh |
| Flashing a board on USB | iOS | Hub | The board on the hub, the image sent with board.write |
| Flashing a board on USB | Windows | Hub | The board on a hub. No COM ports in the app yet. Native plan: Open COM ports through the Win32 serial calls over FFI, the way the native serial layer does on macOS and Linux, and list them with SetupAPI. |
| Serial terminal and board setup over USB | iOS | Hub | The board on the hub |
| Serial terminal and board setup over USB | Windows | Hub | The board on a hub. No COM ports in the app yet. Native plan: Open COM ports through the Win32 serial calls over FFI, the way the native serial layer does on macOS and Linux, and list them with SetupAPI. |
| Flashing a Pico by its drive | iOS | Gap | Plan: Save the .uf2 onto the BOOTSEL drive through the system file picker, which mounts USB drives. Shows: Hidden |
| Flashing a Pico by its drive | macOS | Gap | Plan: Find the mounted RPI-RP2 volume and copy the image onto it. Shows: Copy the .uf2 by hand |
| Flashing a Pico by its drive | Windows | Gap | Plan: Find the RPI-RP2 drive letter and copy the image onto it. Shows: Copy the .uf2 by hand |
| Flashing a Pico by its drive | Linux | Gap | Plan: Find the mounted RPI-RP2 volume and copy the image onto it. Shows: Copy the .uf2 by hand |
| Debugging a board through a probe | Android | Gap | Plan: Probe targets on a computer or the hub, with this device as the hub's screen, phase 9 of the maker engine design. Shows: Debugging a board comes with probe targets |
| Debugging a board through a probe | iOS | Gap | Plan: Probe targets on a computer or the hub, with this device as the hub's screen, phase 9 of the maker engine design. Shows: Debugging a board comes with probe targets |
| Debugging a board through a probe | macOS | Gap | Plan: Probe targets through OpenOCD and SWD or JTAG, phase 9 of the maker engine design. Shows: Debugging a board comes with probe targets |
| Debugging a board through a probe | Windows | Gap | Plan: Probe targets through OpenOCD and SWD or JTAG, phase 9 of the maker engine design. Shows: Debugging a board comes with probe targets |
| Debugging a board through a probe | Linux | Gap | Plan: Probe targets through OpenOCD and SWD or JTAG, phase 9 of the maker engine design. Shows: Debugging a board comes with probe targets |
| Boards on Wi-Fi: hellos, peripherals, updates | iOS | Hub | Hellos are broadcasts, so the hub hears them |
| Wi-Fi networks and channels | iOS | Blocked | Rule: iOS gives apps no list of nearby networks: the hotspot helper that can see them is reserved for hotspot apps. Shows: Says iOS has no Wi-Fi list |
| Compiling edited code exactly | Android | Gap | Plan: A compile command on the hub that runs arduino-cli there and returns the image, phase 6 of the learn design. Shows: The interpreter runs it |
| Compiling edited code exactly | iOS | Gap | Plan: A compile command on the hub that runs arduino-cli there and returns the image, phase 6 of the learn design. Shows: The interpreter runs it |
| A lesson's build step on the real board | iOS | Hub | The board on the hub |
| A lesson's build step on the real board | Windows | Hub | The board on a hub. No COM ports in the app yet. Native plan: Open COM ports through the Win32 serial calls over FFI, the way the native serial layer does on macOS and Linux, and list them with SetupAPI. |
| A project's tests on the real board | iOS | Hub | The board on the hub |
| A project's tests on the real board | Windows | Hub | The board on a hub. No COM ports in the app yet. Native plan: Open COM ports through the Win32 serial calls over FFI, the way the native serial layer does on macOS and Linux, and list them with SetupAPI. |
| Being the hub | Android | Blocked | Rule: A phone never listens for other devices (the hub design rejects phone-to-phone links). Shows: Runs its own home instead |
| Being the hub | iOS | Blocked | Rule: iOS suspends an app soon after it leaves the screen and has no long-running background service an app may start. Shows: Uses a hub instead |
| Being the hub | Windows | Gap | Plan: Run the Linux hub inside the Linux subsystem for Windows. The Windows build cannot serve the hub itself: Dart has no Unix domain sockets on Windows, and the hub opens no network port. Shows: Use a hub on another computer |
| Agents over MCP and the omni CLI | iOS | Hub | An agent on the hub computer |
| Notifications and questions from automations | Windows | Gap | Plan: Toast notifications from the Windows runner on omniden/notify. Shows: Not shown here. Other devices in the home show them |
| Notifications with the app closed | iOS | Gap | Plan: Push from the hub through the platform push service, which needs a push key from the developer account. Shows: Questions still waiting show when the app opens |
| Notifications with the app closed | macOS | Hub | omni hub on this computer keeps running |
| Notifications with the app closed | Windows | Gap | Plan: Toasts from a background task, once toasts land. Shows: Not shown here. Other devices in the home show them |
| Notifications with the app closed | Linux | Hub | omni hub on this computer keeps running |
| Speaking on a speaker | iOS | Hub | The hub's speech |
| Speaking on a speaker | Windows | Hub | The hub's speech. Native plan: The system speech engine through a PowerShell script. |
| Spoken commands | Android | Gap | Plan: Assistant app actions on Android and app intents on iOS and macOS that call the same commands as the app. Shows: Not built anywhere |
| Spoken commands | iOS | Gap | Plan: Assistant app actions on Android and app intents on iOS and macOS that call the same commands as the app. Shows: Not built anywhere |
| Spoken commands | macOS | Gap | Plan: Assistant app actions on Android and app intents on iOS and macOS that call the same commands as the app. Shows: Not built anywhere |
| Spoken commands | Windows | Gap | Plan: Assistant app actions on Android and app intents on iOS and macOS that call the same commands as the app. Shows: Not built anywhere |
| Spoken commands | Linux | Gap | Plan: Assistant app actions on Android and app intents on iOS and macOS that call the same commands as the app. Shows: Not built anywhere |
| Updating the app | iOS | Blocked | Rule: iOS installs apps only from the store, a beta channel or device management, and an app may not download code to run. Shows: Opens the release page |
| Updating the app | macOS | Gap | Plan: Download the signed zip and replace the app bundle in place. Shows: Opens the release page |
| Updating the app | Windows | Gap | Plan: Download the release and run its installer. Shows: Opens the release page |
| Updating the app | Linux | Gap | Plan: Download the release bundle and unpack it over this one. Shows: Opens the release page |
| Updating the hub | Android | Hub | omni hub update on the hub |
| Updating the hub | iOS | Hub | omni hub update on the hub |
| Updating the hub | Windows | Hub | omni hub update on the hub |

<!-- platform-parity:end -->

## Gaps by user impact

### Closed in this round

1. **Hub mode on iOS, macOS, Windows and Linux.** The in-app runtime reads the saved home mode and opens a hub client over SSH, with the last answers kept for when the hub is out of reach, the way the Android service does. Settings, Home runs on now shows everywhere, and switching closes the home and opens it again. This one change gives an iOS phone automations that run with the app closed, device discovery and broadcasts without the multicast entitlement, webhooks, speech and the hub's boards.
2. **Board flashing and the serial terminal from a phone, through the hub.** A phone session could not send `board.flash`, because its `file` names a file on the hub computer. The new `board.write` takes the image bytes instead and opens no file, and the hub client turns the app's `board.flash` of a file on the phone into a `board.write` of its bytes, so no screen changes. The phone allowlist now includes `board.write` and `serial.open`, `serial.write`, `serial.send`, `serial.set` and `serial.close`, each held to a USB serial port path. `omni board write` sends the same from another computer.
3. **Notifications and questions on iOS and macOS.** A shared Swift bridge answers omniden/notify with local notifications, one action per answer, a reply box for typed answers and a timeout that takes the question down. The answer goes back to Dart and on to the engine or the hub as `ask.answer`. Linux shows them with `notify-send`, its actions waiting for a pick.
4. **NFC tags on iOS.** The NFC adapter reads and writes iOS phone tags. The system shows a reader sheet for each session, so on iOS the reader opens only when the person taps Scan a tag on the NFC tags page, never on its own.
5. **The hub on Linux.** The CLI keeps secrets in a private file (mode 0600 in a 0700 folder, refused when other users can read it) on Linux and Windows. `omni hub install` writes a user service for the hub and a daily backup timer and prints the step that keeps it running with nobody logged in, and `omni hub update` restarts that service.
6. **USB boards on macOS and Linux.** The engine already flashed and read boards through native serial there, but the app hid every USB board option off Android. Those platforms now show them.
7. **Backups visible on iOS.** The app's folder, where backups are kept, now shows in the Files app.

### Still open, most impact first

1. **Notifications on an iOS phone with the app closed.** iOS shows a closed app's notifications only through the platform's push service, which needs a push key from the developer account and a sender on the hub. Questions still waiting show when the app opens.
2. **Discovery and broadcasts natively on iOS.** The engine's mDNS, SSDP, Tuya and Wake-on-LAN packets need the multicast networking entitlement, which the platform grants on request. Through the hub they work now.
3. **This iOS phone's own readings as triggers.** Battery, charging, Wi-Fi, Bluetooth, Focus, the app opened and back tap can reach the engine through an app intent that the system's automation app calls. Other apps' notifications and media, the screen and calls stay blocked.
4. **Phone actions on iOS.** Speaking, the torch, vibrating, sounds, links, messages, and alarms and timers through the alarm framework, in Swift on omniden/phone_actions. Ringer, Do Not Disturb, system volume and other apps' media have no iOS API.
5. **Serial ports on Windows.** COM ports through the Win32 serial calls. Until then a Windows computer flashes and reads boards on a hub.
6. **Notifications on Windows.** Toasts from the Windows runner on omniden/notify.
7. **The live TV mirror off Android.** A hardware H.264 decoder per platform on omniden/mirror. Screenshots that refresh work everywhere.
8. **Exact compiles of edited code on phones.** A compile command on the hub that runs arduino-cli there, phase 6 of the learn design. The interpreter runs edited code offline on every platform.
9. **Calendar triggers on iOS and macOS.** The calendar store in Swift.
10. **TV file tools from a phone in hub mode.** Installing an app, copying files and backing up an app are refused from a phone session because each reads or writes a file on the hub computer. Variants that carry the bytes, as `board.write` does, would close it.
11. **Widgets, quick controls, shortcuts and share-in on the desktops and in a share extension.**
12. **Bluetooth LE scanning on Linux.** The plugin has no Linux backend.
13. **Flashing a Pico by its drive off Android.** Copying the .uf2 onto the BOOTSEL drive.
14. **Updating the app off Android and iOS.**
15. **NFC on computers.** USB smart-card readers.
16. **Spoken commands.** Not built on any platform.
17. **The hub on Windows.** Dart has no Unix domain sockets on Windows, and the hub opens no network port, so the Windows build refuses to serve and points to the Linux hub inside the Linux subsystem for Windows. That route is not tried on a Windows machine yet.

### Blocked by a platform rule

- iOS gives no app another app's notifications or media, the screen state, or the call state while it is not running.
- iOS gives apps no list of nearby Wi-Fi networks. The hotspot helper that can see them is reserved for hotspot apps.
- iOS installs apps only from the store, a beta channel or device management, and an app may not download code to run.
- iOS suspends an app soon after it leaves the screen, so an iOS phone cannot be a hub. It uses one instead.
- A phone never listens for other devices, by the hub design, so an Android phone runs its own home and does not serve others.
- Computers expose no motion sensor to apps, so shaking is a phone trigger.
- Linux desktops share no widget surface an app can add to, so the Favourites screen stands in.

## Steps only the owner can do

These need the owner's developer account or a computer the app cannot reach.

1. **Sign the iOS and macOS apps.** In `ios/Runner.xcodeproj` and `macos/Runner.xcodeproj`, set a development team on the Runner and FavouritesWidget targets. The widgets, control center controls and app intents are built and embedded, and they run once a team signs them.
2. **Register the app group** `group.com.jashnm.omnidenApp` on the developer portal for `com.jashnm.omnidenApp` and `com.jashnm.omnidenApp.FavouritesWidget`. The macOS Debug and Profile builds carry no app group, so on a Mac the widgets update only in a signed Release build.
3. **Turn on NFC Tag Reading** for the iOS app id. The entitlement is in `Runner.entitlements`, and a paid team is needed to sign it for a phone.
4. **Request the multicast networking entitlement** for the iOS app, then add `com.apple.developer.networking.multicast` to `Runner.entitlements`. Discovery and broadcasts then work on the iOS phone without the hub.
5. **Allow location all the time and notifications** on the iOS phone the first time the app asks, so places and questions work.
6. **Install the hub on a Linux computer:** copy a Linux `omni` to `~/.local/bin/omni`, run `omni hub install`, place the printed sshd snippet with sudo, run `loginctl enable-linger <you>` once, and allow UDP 38900 and 38951 in the firewall.
7. **For a hub on Windows,** install the Linux subsystem, then follow the Linux steps inside it.

## Decisions

1. **Phones may write firmware to a board on the hub** [Approved here, for the owner to confirm]: `board.write` carries the bytes and the hub opens no file, the port must be a USB serial port, and `board.flash`, which names a hub file, stays refused. Keeping all flashing on the hub computer [Rejected]: an iOS phone could then never flash a board.
2. **The CLI and the hub keep secrets in a private file on Linux and Windows** [Approved]: a hub runs as a service before anyone logs in, when the desktop keyring is still locked. The hub design already accepts that someone who takes the hub computer can read the device keys on its disk.
3. **An iOS phone reads NFC tags only when asked** [Approved]: the system's reader sheet covers the screen, so opening it on every return to the app [Rejected] would block the app.
4. **One capability table in the engine** [Approved]: the app's device features follow it and a test holds them together, so a new platform check cannot drift from the doc.
