# Changelog

Every release has its own version number, and releases go out in order. A minor version (1.1.0, 1.2.0) gathers a set of features that belong together. A patch version (1.1.1) only fixes what the last minor version shipped.

To release, set the version in `packages/omniden_app/pubspec.yaml`, `packages/omniden_engine/lib/src/version.dart` and the app's What is new list, add its section here, then push the tag `v<version>`. The release workflow refuses a tag that does not match the version, and a test keeps this file and the in-app list the same text.

## 1.1.0 - 22 Dec 2026

- Projects: plan a build from its goal and requirements, track the parts you have and need, keep every version of the code, test it in the simulator and then on the board, and keep tasks and a build log with photos. A finished project joins your home, with its requirements offered as automations.
- My parts: one list of the parts you own, which lessons and projects both read.
- Learn: lessons for Foundations, Uno, ESP32, ESP32-S3 and ESP32-C3, each with a circuit to build, a sketch to run, exercises and a quiz, drawn scenes you can play with, and good building habits from the first lesson.
- A simulator in every lesson: the breadboard, parts and wires behave like the real ones, and Uno, Nano, ESP32 and Pico W sketches run with no board plugged in.
- ESP32 sketches join a simulated Wi-Fi with a browser, MQTT, web requests and a phone over Bluetooth.
- The Workbench: build your own circuit with wires you place on purpose, write and run its code, Layers to hide, lock and group parts, and diagram.json import and export to move a circuit to and from online simulators.
- Every sample runs in the simulator on every board it lists, with IR, 433 MHz, RFID and radar parts, and circuits drawn safely for 3.3 V boards.
- One design across every screen, home screen widgets, and a full TV remote.
- Presence nodes and Bluetooth beacons tell the home who is in, and intruder alerts tell you when someone should not be.
- Steadier across houses, networks and backups, and a light that lost power answers again without restarting the app.

## 1.0.0 - 19 Nov 2026

- A new look: bigger text and buttons, devices as large tiles, automations as colour cards and stacked blocks, and details tucked into sections until you open them.
- Light mode, following your phone, with Light and Dark in Appearance.
- A time automation in a few taps, with Time first and Weekdays as one choice.
- Set where home is by searching for your city, offline.
- A device that stops answering says so everywhere, and its Activity shows when it stopped and came back.

## 0.11.0 - 19 Nov 2026

- WiZ lights: every WiZ scene your bulb plays, from Ocean to Night light, with speed for the moving ones.
- A colour wheel and swatches, warm and cool white channels, and white presets from candle to cool daylight.
- Automations and scenes can set a WiZ scene, colour or white, and a captured scene brings the light back exactly as it was.
- A light's row says what it is doing, such as On, Ocean, 60%.

## 0.10.0 - 17 Nov 2026

- Every screen is rebuilt on one set of page layouts, so lists, details, forms and editors look and behave the same everywhere.
- Large text wraps instead of cutting off, and in landscape the add button sits in the side rail.
- Automations: Test run, Try as if and Runs are separate pages, Duplicate saves a copy that starts off, and filters show counts.
- Times follow your phone's 12 or 24-hour setting, and errors read as plain sentences.
- A TV that answers again shows as online on every screen.

## 0.9.0 - 17 Nov 2026

- Houses: keep each home on its own, with its own devices, rooms, automations, scenes, mode and location. Switch at the top of Home, or let Omni Den switch when you arrive.
- Your home becomes the first house. Rename it from the switcher.
- A calmer Home: no streaks or scores in the way. Your activity is in Settings.
- WiZ lights on newer firmware: add your WiZ home key once on the light's page, and values always fit what the bulb takes.

## 0.8.0 - 14 Nov 2026

- A new Home: your day in one card at the top, and cards with depth.
- A short setup on a new phone: you, where home is, your home Wi-Fi, your first device and automation. Restore a backup or connect to a hub from an empty home.
- Help on every device setting, including how to get a Tuya local key, and a ? on each main screen.
- Recently removed keeps automations for 30 days, and the phone backs itself up every day.
- Automations keep running if Android stops the app, and use far less battery.
- Safer: agents cannot touch another phone's screen, and phone actions they add wait for your approval.
- Many fixes: rooms in real percent, scenes keep lights off, timed automations across clock changes, plain error messages.

## 0.7.0 - 13 Nov 2026

- See any automation as a diagram: checks are decisions with a yes and a no, steps that run together sit side by side. Switch between Sentence and Diagram at the top of the editor.
- Change it right there: tap a box to edit it, + on a line to add a step or a check, long press to move, copy or remove.
- Watch it run: the last run lights the path it took and what each check saw, and a running automation lights up step by step.
- Changes made from the computer, an agent or another phone show at once.

## 0.6.0 - 12 Nov 2026

- Rules that wait: "when the door has been open for 5 minutes", the first person home, the last person out, and "every hour at :05".
- Your phone can act: speak, vibrate, torch, ringer, media keys, open an app, set an alarm or timer. And react: before your alarm, calls, music, your calendar, a shake.
- House modes, timers, a room as one light, and "Save how things are now" as a scene.
- Weather at home, lights that follow the sun, away lighting, and energy use for plugs that measure it.
- Type what you want, and suggestions from your habits.
- Why did it not run, Try as if, conflict warnings and History with Restore on every automation.

## 0.5.0 - 12 Nov 2026

- Control another Android phone: see and record its screen, tap on it, manage its apps and permissions, and move files both ways. Pair it with the code from Wireless debugging under Add, Another phone.
- Run your home on a computer at home: every phone that connects sees the same devices and automations, and each phone still tells the hub where its person is.
- Questions and notifications can go to one person, and each phone shows only its own.

## 0.4.0 - 12 Nov 2026

- Your home today: what your automations did, the taps they saved you, your streak and achievements to earn, with a little confetti.
- Tiles show the real thing: a light in its own colour and brightness, a sensor reading, the app on the TV. Tap a tile to open it, tap its icon to switch it.
- A Surprise me tile runs a random scene, and Run tiles spring and tick.
- Swipe an automation to turn it off or remove it, with Undo.
- Pick the app for "An app opens" from your phone, and do one thing to each device in a room.
- Questions from automations pop up with their buttons showing.
- A live mouse pointer on the TV with the new pointer helper.
- New devices: Tuya lights and newer Tuya plugs, Hue colours, older Shelly plugs, Roku and Sonos.
- Appearance: teal, your wallpaper colours, or pure black.

## 0.3.0 - 12 Nov 2026

- Rules read like sentences: tap a blue word to change just that part, and use what an earlier step found, such as a web reply or your answer.
- Add step, trigger and condition open one searchable library with suggestions. Search an app's name to open it on the TV.
- Automations can ask you first, or ask a question mid-run, right from the notification, and tell you when they run.
- New steps: ask, get a value, text, calculate, date and time, and repeat with each.
- New triggers: an app opens, a notification arrives, a Bluetooth device connects, the screen or Do Not Disturb changes.
- Run scenes and automations from a home screen widget, a Quick Settings tile, the share sheet or the app icon, and from the new Run grid on Home.
- Automations take a colour and an icon, and templates are a gallery.

## 0.2.0 - 10 Nov 2026

- Scenes sit in Automations now, next to what they belong with, and Settings is grouped by your home, this phone, agents and your data.
- Back up to a cloud drive or another app from Settings, Backup and restore, and restore from a file in Download or a cloud drive.
- Rules can start at sunrise or sunset, and send a web request.
- Variables, the SSH host key of a computer, Duplicate on a rule, and Make an automation with it on a device page.
- Agents keep to the access you gave them in every tool.

## 0.1.0 - 9 Nov 2026

- The first Omni Den: devices, rules, scenes, places, NFC tags, the TV control centre, boards over USB and agents over adb.
