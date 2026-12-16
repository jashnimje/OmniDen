# Omni Den roadmap

> Status: active, version 1.0.0. What works today, what still has to be proven on real hardware, and what is planned. The design behind each item is [engine-design.md](engine-design.md).

Android is the only app target. A macOS computer runs the `omni` CLI for development and, optionally, the always-on hub.

## What works today

- **The engine and the CLI.** Every action is a core API command, reached from the app, the `omni` CLI and MCP alike. Data in SQLite, secrets in the macOS keychain or the Android keystore, daily backups while the hub runs, and export and import of a whole home.
- **Devices.** 26 built-in drivers: Philips WiZ (scenes, colour, white channels, a whole home from the WiZ app's export), Tuya plugs and lights (protocol 3.3, with 3.4 and 3.5 framing), Shelly Plus and Gen1, Philips Hue lights on a bridge, Home Assistant entities and sensors, MQTT devices (Tasmota, Zigbee2MQTT, plain topics), Roku, Sonos, Android TV and Fire TV over ADB, LG webOS and Samsung Tizen TVs, Android phones over Wireless debugging, Mac and Linux hosts over SSH, Omni Den boards and the weather. Discovery by UDP broadcast, mDNS, SSDP, Tuya announcements, USB serial and board hellos, and address healing for devices that move.
- **Things beyond devices.** The phone, people, places and NFC tags are things, so presence by Wi-Fi, a scanned tag or a phone event works like any device state. The phone feeds its battery, Wi-Fi, notifications, the app in front, calls, media, the calendar, Bluetooth, the screen, Do Not Disturb, shake and face down.
- **Automations.** Links, rules (when, only if, then, with waits, branches, groups, asks, web requests and keep steps), scenes and raw flow graphs, all compiled to one flow engine. The app edits rules as stacked blocks or as a diagram that lights up with a run. Test runs, Try as if, the run log, why a run was skipped, versions, Recently removed, conflicts and habit suggestions.
- **Home helpers.** Houses (several homes in one engine), house modes, timers, alerts, energy from plugs that report it, lights that follow the sun, away lighting and the weather.
- **Automation depth.** Places by GPS area beside Wi-Fi and beacons, each phone moving its own person. A sun condition that moves with the seasons. MQTT: a message trigger, a publish step and a topic browser that sends and clears kept messages. Sharing one automation as a file or text, importing one for approval, and templates saved from an automation. A security mode with arm away, arm at home, entry and exit delays, sirens and an offered arm-when-everyone-leaves automation. A home logbook, with Home's Activity showing the day's changes and runs one line per device and automation, long-term history with charts and energy cost over days, weeks and months. Scheduled backups to a folder the user picks or the share sheet. The editor offers any of, not, a trigger's message, run mode and cooldown. Webhooks on the hub, with a token per webhook.
- **Network tools.** A network scanner with each device's name, address, maker (on a computer and the hub) and open ports, which remembers what it has seen and can tell you when a new device joins. Ping and a port check for any device, Wake-on-LAN for any saved computer with an automation step for it, and watching a device so rules start when it stops answering. A speed test with history, on tap or on a schedule. A Wi-Fi channel view with the quietest channel, on Android and a computer.
- **The TV control centre.** Remote, apps, settings, files, a console and the screen for Android TV, and the same for a second Android phone.
- **Boards.** One firmware for ESP32, ESP8266, Pico W and Uno, pins named at runtime, IR, 433 MHz RF and NFC readers, and flashing from the phone's USB for ESP32, ESP8266 and Uno.
- **Lessons.** The Foundations track (8 lessons) and the Uno and Nano track (20), built into the engine. Each has seven sections, a circuit the simulator runs, a sketch with its compiled program, two or three exercises with answers, and a quiz. `omni learn` lists, shows, wires, flashes and checks them, in the simulator or on the board, and keeps progress in the engine database and in backups. Six Uno lessons wait for a part model (the motion sensor, a transistor, the relay module, the Bluetooth module and the shift register), so their checks run on the board only. In the app, Make shows the next lesson with Continue and each track with its progress. A lesson page has the seven sections in order: the parts marked had or missing, the wiring lit one run at a time on the breadboard and the schematic, the sketch coloured with its key lines marked and an editor whose code runs on the offline interpreter, the simulator with Check, Install on board (not on iOS), the exercises with a hint, a check of the learner's own code and the answer, and the quiz.
- **The hub and agents.** `omni hub` on a computer at home with phones as clients over SSH, and `omni mcp` for AI agents at the access level the user picks, with approval for anything high risk.
- **Outside the app and Home.** A Favourites widget, three Quick Settings tiles and the system's device controls on Android that show each favourite's state and switch it in place, asking to unlock first for a lock or a door, and launcher shortcuts to add a device and make an automation or a scene. Home's row of kinds, Arrange Home with wide tiles, Undo after a scene, a device found later as one notice, a suggested favourite and Look for them all again in Needs you. Drafts, rules saved off with what they still need, every step kind listed with an example, and a device standing in for another in its automations.
- **The app.** The design system in [DESIGN.md](../DESIGN.md), light and dark themes, text up to 200 %, and a foreground service that keeps automations running with the screen off.

## Waiting on real hardware

These are built and pass against loopback fakes, the native virtual board or the emulator, but have not run on the real thing:

- Every lesson's check on a real Uno: `omni learn verify --board` reading the serial port, and flashing a lesson from the phone.
- A physical board: a pin round trip over USB and Wi-Fi, an IR send a receiver decodes, an RC522 or PN532 reading real tags, and flashing from the phone.
- The iOS and macOS Favourites widget and controls, which build but need a development team and the app group before they can share data.
- An LG or Samsung TV, a Hue bridge, Home Assistant, an MQTT broker (rules, publish and the topic browser), Roku and Sonos.
- GPS areas firing on a phone with the screen off, and on iOS at all. The backup folder picker and a copy with the screen off. A security alarm notification and a real siren plug. A webhook called from another device on a private network.
- The network scanner on a real home network: names from mDNS and NetBIOS, makers from the hub's ARP table, a new device alert from the hub's own scans, Wake-on-LAN waking a real computer, and the Wi-Fi channel list on a real phone.
- Tuya protocol 3.4 and 3.5 on a real device, and energy figures from a real plug.
- On a phone: NFC reading and writing, the calendar, alarms, headphones, Do Not Disturb, a Wi-Fi leave and return with the phone in a pocket, and a full day of battery use.
- The hub on a real macOS computer, started at login, with its SSH server on and a phone pairing on the LAN.
- A Wireless debugging phone on the LAN, and TV address healing and volume through an HDMI-CEC soundbar.

## Planned

- **Presence.** BLE scanning on the phone with scan filters, and presence from a hub (a phone on the LAN, a computer idle or locked).
- **Editing.** A canvas editor for raw flow graphs, run errors worded with step names, variables picked from the ones automations use, and typed setup fields with help text.
- **More devices.** Hue groups, scenes and push, Home Assistant push over its WebSocket, Cast, Matter through a sidecar, ESPHome's native API, IR learning, Wake-on-LAN and SSDP discovery for LG and Samsung TVs, and a Windows host over SSH.
- **Boards.** Pico W flashing from the phone, over-the-air updates for ESP32 and Pico W once their security design is done, and custom sketches compiled on a computer and flashed from the phone.
- **The CLI and hub on Linux and Windows**, such as a small single-board computer, with their own secret stores and a system service that starts the hub.
- **Agents.** An architect in the app that shows a diff for approval before it saves, device state as MCP resources, and JSON Schemas for driver manifests and flows.
- **Accounts and sync**, deferred: sign-in, an encrypted change log in the user's own cloud drive, and a rule for which device runs an automation when several see the trigger.
- **Clean-up.** The `flow.*`, `link.*` and `zone.*` command names move to `automation.*` and `place` names one release after the app stops calling them.
