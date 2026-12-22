---
id: esp32-06
track: esp32
number: 6
title: Join Wi-Fi, with the password kept out of the sketch
plan: 25
board: esp32
goal: Put the ESP32 on the home Wi-Fi through its own setup page, so the password is never in the sketch, and have it rejoin by itself when the network goes away.
parts:
  - {name: Green LED, kind: led}
  - {name: 220 Ohm resistor, kind: resistor}
safety: >-
  Anything on the home Wi-Fi can be reached by every other device on it.
  Keep the board on your own network, and never forward a port on the
  router to it, which would let anyone on the internet reach it.
datasheet: ESP32 datasheet, "Wi-Fi Radio" and the current table in "RF Power-Consumption Specifications" (the transmit current).
check:
  kind: serial
  run_ms: 14000
  steps:
    - {at_ms: 1000, fetch: "http://192.168.4.1/wifisave?s=Home&p=password1"}
    - {at_ms: 6000, send: "drop\n"}
  lines:
    - Joining Wi-Fi, or opening the setup network Den-Setup
    - "/Joined .+/"
    - "/IP: \\d+\\.\\d+\\.\\d+\\.\\d+/"
    - "/Signal: -\\d+ dBm/"
    - "/Wi-Fi lost, next try in \\d+ s/"
    - Rejoining
    - "/Back on Wi-Fi\\. Joined .+/"
  prompt: >-
    Open the serial monitor at 115200 baud. On a phone, join the network
    Den-Setup (password den-setup-1), pick your home network on the page
    that opens and type its password. The board prints its address and
    signal. Switch the router off and on again: the board says it lost
    Wi-Fi, then rejoins by itself.
quiz:
  - question: Where does the home Wi-Fi password live once the board has joined through Den-Setup?
    choices:
      - In the sketch, as a constant
      - In the chip's flash, saved when it joined
      - Nowhere, it is typed again at every start
    answer: 1
    why: The chip saves the network it joined in its own flash, and WiFi.begin() with no name joins it again. The sketch never holds the password, so a copy of it can be shared safely.
  - question: One network reads -58 dBm and another -68 dBm. How much weaker is the second?
    choices: [10 percent weaker, Half as strong, A tenth as strong]
    answer: 2
    why: dBm counts in decibels, and every 10 dB down is a tenth of the power. -68 is 10 dB below -58, so it brings a tenth of the power.
  - question: Why does the sketch wait longer after each failed try to rejoin?
    choices:
      - The chip needs time to cool down
      - A router that is off for an hour should not be asked every few seconds all that time, and the wait resets once it is back
      - WiFi.begin() only works once a minute
    answer: 1
    why: Each try costs current and fills the air with requests. Doubling the wait up to a minute keeps trying, quickly at first, without hammering a network that is gone for a while.
---

## Learn

The ESP32 has a Wi-Fi radio inside it. In **station mode** it joins a network the way a phone does: it finds the **access point** (the router, by its network name, the **SSID**), gives the password, and gets an address on the home network by **DHCP**, the router handing out addresses. From then on anything on the same Wi-Fi can talk to it, and the next lessons do just that.

### Scene: wifi-join (ssid: Home, name: den-light, mdns: no)

Read it top to bottom: the board scans and hears Home, joins with the password, and asks the router for an address. Which address is the router's choice, so it differs from one network to the next: the simulator's router gives this board 192.168.1.100. A name the board gives itself on the network comes in lesson 7.

Joining needs the password, and the easy way is to type it into the sketch. That is the habit to avoid. A sketch gets copied, shared and put online, and the password goes with it. This sketch never holds it. It uses the WiFiManager library: the first time the board starts, it finds no saved network and opens a network of its own, **Den-Setup**. A phone joins Den-Setup, a setup page opens, and you pick the home network and type its password there. The chip saves them in its own flash, joins, and closes Den-Setup. Every start after that it joins the saved network straight away.

A network does not stay up for ever. The router restarts, someone moves it, the signal fades. A board that only joins in `setup()` sits offline until someone presses EN. So `loop()` keeps watching `WiFi.status()`. When it is no longer `WL_CONNECTED` the sketch waits, then calls `WiFi.begin()` with no name, which rejoins the saved network. If that fails it waits twice as long before the next try, up to a minute, so a router that is off for an hour is not asked every few seconds.

The signal strength is the **RSSI**, in **dBm**: decibels compared with one milliwatt. Every reading is negative, and nearer zero is stronger. -50 dBm is excellent, around -60 is good, -70 is fair and below -80 is about where a link starts to drop. Every 10 dB down is a tenth of the power, so -80 dBm brings a tenth of what -70 does.

### Scene: rssi (at_m: 2, metres: 10)

The lesson's network reads -58 dBm in the simulator. Taking that as the reading 2 m from the router, in open air the signal falls by 6 dB each time the distance doubles, so at 10 m it is about -72 dBm, past fair. Walls and floors take more.

### Good practice

- Keep Wi-Fi and broker passwords out of the sketch and every copy of it. Here the setup page puts them in the chip's flash.
- Rejoin by yourself, and wait longer after each failed try, up to a limit, so a long outage does not mean a flood of tries.
- Put a 100 uF to 470 uF capacitor across 3V3 and GND close to the board when it runs from anything but a short USB cable. The radio draws bursts of about 240 mA while it sends, and the capacitor covers them.
- If the board restarts and says brownout, the supply sagged during one of those bursts. Use a better cable or supply, and the capacitor, before looking at the code.
- Keep the board on your own Wi-Fi, and never forward a router port to it.

### The deeper idea

The ESP32 datasheet gives about 240 mA while the radio sends at full power, and about 100 mA while it listens, against roughly 30 to 70 mA with the radio off. A USB port gives 500 mA, which sounds like plenty, but a long thin cable drops voltage on every burst. The board's 3.3 V regulator then cannot hold its output, the chip's **brown-out detector** sees the supply dip and restarts the chip on purpose, rather than let it run wrongly. The serial monitor shows `Brownout detector was triggered`, and `esp_reset_reason()` says brown-out on the next start.

The setup page is a web server on the board's own access point, at 192.168.4.1. Its form sends the network name and password to `/wifisave`. That is how the simulator's check fills it in: it opens `http://192.168.4.1/wifisave?s=Home&p=password1`, as a phone's browser would.

## Wire

- IO23 -> 220 Ohm resistor -> green LED long leg.
- LED short leg -> GND.

The LED shows whether the board is joined: on while it is, off while it is not. At 3.3 V a green LED takes (3.3 V - 1.9 V) / (220 + 33 Ohm) = 5.5 mA. Wi-Fi needs no wiring, but power the board from a good cable, and add the capacitor across 3V3 and GND if it will run from a long cable or a battery.

## Code

```cpp
#include <WiFi.h>
#include <WiFiManager.h>
```

`WiFi.h` comes with the ESP32 boards package. `WiFiManager.h` is the setup page library.

```cpp
if (!wifiManager.autoConnect(SETUP_NAME, SETUP_PASSWORD)) {
  Serial.println("No network picked, restarting");
  ESP.restart();
}
```

`autoConnect` joins the saved network if there is one. If not, it opens Den-Setup and waits there until a network is picked, for at most `SETUP_TIMEOUT_S` seconds. `SETUP_PASSWORD` only guards Den-Setup itself, so a neighbour cannot set your board up. It is not the home password.

```cpp
Serial.printf("Signal: %d dBm\n", WiFi.RSSI());
```

`WiFi.SSID()`, `WiFi.localIP()` and `WiFi.RSSI()` say which network, what address and how strong.

```cpp
} else if (!connected && millis() - lastTryMs >= waitMs) {
  Serial.println("Rejoining");
  WiFi.begin();
  lastTryMs = millis();
  waitMs = min(waitMs * 2, LONGEST_WAIT_MS);
}
```

Three cases in `loop()`: just rejoined, just lost, and lost long enough to try again. `WiFi.begin()` with nothing in its brackets joins the saved network. `min()` keeps the wait at a minute at most, and a rejoin puts it back to five seconds. None of it waits with `delay()`, so `loop()` keeps coming round, as lesson 08 of the Uno track taught.

## Simulate

Run it. The serial monitor says it is opening Den-Setup, because the simulated board has no saved network yet. The check plays the phone: after a second it opens the setup page's save address with the network Home and its password. The board joins, the LED lights, and the board prints its address, 192.168.1.100, and its signal, -58 dBm. Type `drop` in the serial monitor. The sketch leaves the network, as if the router had restarted. The LED goes out, and five seconds later the board tries again by itself.

### Scene: timing (pins: IO23, from_ms: 0, to_ms: 14000)

IO23 is the status LED over the check's run. It comes on at about 2.5 s, once the board has joined, and goes off when `drop` leaves the network at 6 s. The board tries again five seconds later, and the simulated join takes a fixed 1.5 s, so the LED is back on at about 12.5 s.

The `drop` command is only there because the simulator has no router to switch off. The simulator runs your code, not the real chip, and its Wi-Fi is simulated. The check reads the serial port for the join, the address, the signal, the loss, the rejoin and the line that says it is back.

## Build

Install the WiFiManager library from the library manager, flash the lesson and open the serial monitor at 115200 baud.

1. On a phone, open the Wi-Fi settings and join Den-Setup, with the password den-setup-1.
2. A setup page opens by itself. If it does not, open 192.168.4.1 in the phone's browser.
3. Pick your home network, type its password and save. The board joins, and Den-Setup goes away.

Press EN: the board joins straight away, with no setup page. Switch the router off for half a minute and watch the board lose Wi-Fi and rejoin.

- If Den-Setup never appears, the board may already have joined a network it saved earlier: look at the serial monitor.
- The ESP32 joins only 2.4 GHz networks. A router that offers only 5 GHz will not show on the setup page.
- If the board restarts every time it joins, and prints brownout, the supply sags during the radio's bursts: try a short cable and add the capacitor.

## Try it

Three changes on the same circuit and network: the signal in words, the LED blinking while Wi-Fi is lost, and a list of the networks in reach.

## Done

You put the board on Wi-Fi through its own setup page, so the password lives in the chip's flash and never in the sketch, and the board rejoins by itself, waiting longer after each failed try. You read the signal in dBm, and you know why a weak supply restarts a board when the radio sends. Next, a web page served by the board itself.
