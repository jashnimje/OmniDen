---
id: esp32-13
track: esp32
number: 13
title: Wireless updates, done safely
plan: 31
board: esp32
goal: Send a new program to the board over Wi-Fi with a password, and explain the two program slots, rollback and why an update must be signed.
parts:
  - {name: Green LED, kind: led}
  - {name: 220 Ohm resistor, kind: resistor}
safety: >-
  A board that takes updates over the network runs whatever program it is
  sent. Keep it on the home Wi-Fi, never forward a router port to it, and
  always set an update password. A board in a box behind a wall is the one
  you cannot rescue with a USB cable when an update goes wrong, so test
  every update on a board on the desk first.
datasheet: ESP-IDF Programming Guide, "Over The Air Updates (OTA)" (the app partitions and rollback) and "Partition Tables".
check:
  kind: web
  run_ms: 4000
  url: http://den-light.local/
  at_ms: 3000
  contains: ["Firmware 1.0.0", "Updates: ready"]
  prompt: >-
    Open http://den-light.local/ on the home Wi-Fi and see Firmware 1.0.0.
    Change FIRMWARE_VERSION to 1.0.1, pick den-light in the list of ports,
    upload with the password, and reload the page: it says 1.0.1.
quiz:
  - question: An update is half written when the power fails. What does the board run when the power comes back?
    choices:
      - Nothing, it needs a USB cable
      - The old program, because the new one went into the other slot and was never marked as the one to boot
      - Half of the new program
    answer: 1
    why: The new program is written into the slot that is not running. Only once it is complete and checked does the board switch which slot it boots, so a broken write leaves the old program as it was.
  - question: What does an update password stop?
    choices:
      - Anyone on the Wi-Fi from sending the board a program
      - Someone with the password from sending a harmful program
      - A program with a bug from being installed
    answer: 0
    why: Without the password the board refuses the upload. It does not check what the program does, which is the job of a signature.
  - question: The loop() runs a job that takes 30 seconds with delay(). What happens to an update started then?
    choices:
      - It goes ahead as normal
      - It waits, and the computer gives up, because ArduinoOTA.handle() is not called
      - The board restarts
    answer: 1
    why: The board only answers the computer inside ArduinoOTA.handle(). A loop that stops for 30 seconds leaves the computer waiting, and the upload times out.
---

## Learn

Once a board is in a box on the wall, plugging in a USB cable for every change gets old fast. An **over-the-air update**, OTA for short, sends the new program over Wi-Fi instead. The ArduinoOTA library listens on port 3232, announces the board on the network by its name, and lets the computer upload to it as if it were plugged in.

### Scene: wifi-join (ssid: Home, name: den-light)

The last step is the one OTA needs: the board tells the network it is `den-light.local`, as in lesson 7. That name is how the computer finds the board and lists it as a port.

The flash is cut into **partitions**, named parts with a job each, listed in a **partition table** near the start of the flash. The usual table on a 4 MB board has two slots for programs, app0 and app1, of 1.25 MB each, a part for files, and small parts for Preferences and for a note saying which slot to boot. An update is written into the slot that is not running. Only when the whole program has arrived and its checksum matches does the board change the note and restart into the new slot. A write cut short by a power cut or a dropped Wi-Fi leaves the old program untouched. That is why a program can be at most 1.25 MB on that table: the other half is kept free for the next one.

### Scene: ota (step: 1, confirms: yes)

The usual table on a 4 MB board: settings 20 KB, the boot note 8 KB, app0 and app1 of 1.25 MB each, 1.375 MB for files and 64 KB for a crash log. Step through an update: app1 is written while app0 runs, the boot note changes, and app1 starts on trial. Turn off "The new program says it works" and step 5 rolls back to app0.

**Rollback** goes one step further. With it turned on in the bootloader, the new program starts as "on trial". It must say it works, for example once it has joined Wi-Fi, before the next restart. If it crashes first, the bootloader goes back to the old slot.

A password keeps strangers on the Wi-Fi from sending a program. It does not prove the program is yours. A **signed** update does: on the computer, a private key that never leaves it makes a signature of the program, and the board checks that signature with the matching public key before it will boot the program. The ESP32's secure boot can do this check in the chip itself. A board that only ever lives on your desk can skip it. A board on a network you do not run, or one that is hard to reach, should have it.

### Good practice

- Set a password on every board that takes updates, and keep only its hash in the sketch, so a copy of the sketch does not give away a password you may use elsewhere. The hash still opens this board's updates, so keep the sketch itself private too. Pick a long password.
- Sign the program for anything away from home or hard to reach, so the board runs only programs you made.
- Never stop calling `ArduinoOTA.handle()` for long: no long `delay()` in `loop()`, or an update waits until it gives up.
- Keep the board on the home Wi-Fi, and never forward a router port to it.
- Put the version in the sketch and show it, so you can see which program a board is running.
- Try every update on a board on the desk before sending it to one in a wall.

### The deeper idea

The password is not sent as it is. The board sends a random number, the computer mixes it with the password and sends back the hash, and the board does the same sum with the hash it holds. Someone listening on the Wi-Fi sees neither the password nor a reply they could use twice. The hash used is MD5, which a computer can guess a short password from quickly, so the password should be long.

`ESP.getFreeSketchSpace()` gives the size of the slot that is free for the next program. On a real DevKitC with the usual partition table that is 1,310,720 bytes, 1.25 MB. The simulator gives 1,024,000.

## Wire

- IO23 -> 220 Ohm resistor -> green LED long leg.
- LED short leg -> GND.

The LED lights while an update is coming in, so you can see it from across the room. A green LED takes (3.3 V - 1.9 V) / (220 + 33 Ohm) = 5.5 mA.

## Code

```cpp
const char *UPDATE_PASSWORD_HASH = "6d0107a87967ea0747228a171507c6a7";
ArduinoOTA.setPasswordHash(UPDATE_PASSWORD_HASH);
```

The sketch holds the hash of the password, worked out on the computer, not the password. Make your own in a terminal with `echo -n "your password" | md5sum` (or `md5 -s "your password"` where there is no `md5sum`), and paste it in.

```cpp
ArduinoOTA.onStart([]() {
  digitalWrite(LED_PIN, HIGH);
  Serial.println("Update starting");
});
```

`[]() { ... }` is a **lambda**, a small function written where it is used. ArduinoOTA calls it when an update starts. `onError` gets the error number, such as an upload with the wrong password.

```cpp
void loop() {
  ArduinoOTA.handle();
  server.handleClient();
  delay(2);
}
```

The board only answers the computer, and the browser, inside these calls, so `loop()` comes round every few milliseconds.

```cpp
if (millis() - started > JOIN_TIMEOUT_MS) {
  ESP.restart();
}
```

A board that cannot join after 20 seconds starts again rather than waiting for ever. After a bad update, that restart is also what gives rollback its chance.

## Simulate

Run it. The board joins the saved network, prints `Ready for updates at den-light.local`, and serves its page. The simulator has no computer to upload from, so no update ever arrives: the LED stays dark and `Update starting` never prints. The upload itself only happens on the real board.

The check opens http://den-light.local/ at 3 s and looks for `Firmware 1.0.0` and `Updates: ready`, which shows the board joined, took its name and keeps coming round `loop()`.

## Build

Wire the LED and flash the lesson over USB the first time: the board needs ArduinoOTA in it before it can take an update over Wi-Fi. Open the serial monitor at 115200 baud and wait for `Ready for updates`. The computer must be on the same Wi-Fi.

Change `FIRMWARE_VERSION` to `1.0.1`. In the list of ports, a network port called den-light now shows beside the USB one. Pick it, upload, and type the password when asked. The LED lights while the program arrives and the board restarts into it. Reload the page: it says 1.0.1.

- If den-light never shows in the ports, the computer and the board are on different networks, or the network blocks mDNS: check the board's address in the serial monitor.
- If the upload says the password is wrong, the hash in the sketch is not of the password you typed. Work it out again, with no space or newline at the end.
- If the upload stops part way, check the loop has no long `delay()`.

## Try it

Three changes. The first gives scripts a version to read, the second counts the restarts updates cause, and the third keeps updates closed until someone at the board presses a button.

## Done

You updated the board over Wi-Fi with a password, and learned why it is safe to: the new program goes into the free slot, and the board only switches once it is whole. Rollback brings back the old program when the new one fails, and a signature proves the program is yours. Next, a sensor station that puts the whole track together.
