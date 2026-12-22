---
id: esp32-08
track: esp32
number: 8
title: MQTT, the board on the home's message board
plan: 27
board: esp32
goal: Connect the ESP32 to an MQTT broker, switch the LED from a message, publish its state so the broker keeps it, and leave a last will that says when the board has gone.
parts:
  - {name: Red LED, kind: led}
  - {name: 220 Ohm resistor, kind: resistor}
datasheet: The MQTT 3.1.1 specification, the sections on CONNECT (the will and the keep alive), PUBLISH (the retain flag) and topic wildcards.
check:
  kind: mqtt
  run_ms: 4500
  steps:
    - {at_ms: 300, send: "den-broker-1\n"}
    - {at_ms: 3000, publish: den/light/set, value: "on"}
    - {at_ms: 3500, publish: den/light/set, value: "off"}
  topic: den/light/#
  samples: 4
  contains: [online, "off", "on", "off"]
  prompt: >-
    Open the serial monitor at 115200 baud and type the broker password
    once. Watch den/light/# on the broker, then publish on and off to
    den/light/set. The LED follows, and the board answers online, then off,
    on and off on its own topics.
quiz:
  - question: The board publishes "on" to den/light/state with retain set. A phone connects a minute later and subscribes. What does it get?
    choices:
      - Nothing until the light changes
      - The last state, on, straight away, because the broker kept it
      - Every message since the board started
    answer: 1
    why: A retained message is kept by the broker, one per topic, and handed to each new subscriber at once. That is how a phone that opens later still knows the light is on.
  - question: Which subscription receives both den/light/state and den/kitchen/state, and nothing else?
    choices: [den/#, den/+/state, den/state]
    answer: 1
    why: + stands for exactly one level of the topic, so den/+/state matches both. den/# matches everything under den, such as den/light/set too.
  - question: The board's power is pulled. Who publishes "offline" on den/light/online?
    choices:
      - The board, as it switches off
      - The broker, from the last will the board gave it when it connected
      - Nobody, the topic still says online
    answer: 1
    why: A board with no power cannot say anything. It left its will with the broker at connect, and the broker publishes it once the board stops answering.
---

## Learn

A web page in lesson 7 answers whoever asks it. Most of a home works the other way round: many devices tell many others what happened, and none of them wants to know every other device's address. **MQTT** does that with a go-between. A small program, the **broker**, runs on a computer or a hub in the home. Every device keeps one connection open to it. A device **publishes** a message on a **topic**, a name such as `den/light/state`, and the broker passes it to every device that has **subscribed** to that topic. The light does not know who switches it, and the switch does not know where the light is.

Topics are levels split by `/`. Plan them like folders: the room, the thing, then what the message is. This lesson uses three:

- `den/light/set`: the board listens here for `on` or `off`.
- `den/light/state`: the board says what the light is now.
- `den/light/online`: the board says `online`, or the broker says `offline` for it.

A subscriber can use two wildcards: `+` for exactly one level (`den/+/state`) and `#` for everything below (`den/#`).

### Scene: mqtt (topic: den/light/state, payload: on)

A phone subscribes to `den/light/state` and a hub to `den/#`, which takes in that topic too. The board publishes `on` once, to the broker only, and the broker hands a copy to each.

Two features make the states trustworthy. A **retained** message is kept by the broker, the last one on each topic, and handed straight to anyone who subscribes later. The board publishes its state retained, so a phone that opens an hour later still learns the light is on. A **last will** is a message the board leaves with the broker when it connects: if the board vanishes without saying goodbye, the broker publishes it for the board. Here the will is `offline` on `den/light/online`, retained, and the board publishes `online` there each time it connects, so that topic always tells the truth.

The broker wants a user name and a password. The password is kept out of the sketch, as the Wi-Fi password was in lesson 6: the first time, the board asks for it on the serial monitor and keeps it in its flash with the Preferences library, which lesson 12 covers in full.

### Good practice

- Plan topic names before writing code: room, thing, then `set`, `state` or `online`.
- Publish states retained, and commands never retained, or a stale command switches the light again whenever the board reconnects.
- Leave a last will, so the home knows when a board has gone.
- Reconnect to the broker without waiting in a loop: try once, and if it fails let `loop()` go on and try again a few seconds later.
- Keep the broker's password out of the sketch, as the Wi-Fi password is.

### The deeper idea

The board's connection to the broker carries a **keep alive**: when the board has had nothing to send for a while (15 s with this library), it sends a short ping, and the broker answers. `mqtt.loop()` does that, and takes in any messages. When the broker hears nothing for one and a half keep alives, about 22 s, it decides the board has gone and publishes its will. That is why `mqtt.loop()` has to run often, as `server.handleClient()` does in lesson 7.

A message also carries a **QoS**, a quality of service: 0 sends it once and hopes, 1 repeats it until the other side says it arrived. This library publishes at 0, which is fine on a home network, and the will is set at 1. The library also keeps whole messages under 256 bytes by default, so send short text, not whole pages.

## Wire

- IO23 -> 220 Ohm resistor -> LED long leg.
- LED short leg -> GND.

The same 5.7 mA LED as before. The board joins the network it saved in lesson 6.

## Code

```cpp
bool ok = mqtt.connect(CLIENT_ID, BROKER_USER, brokerPassword.c_str(),
                       TOPIC_ONLINE, 1, true, "offline");
```

One call connects and leaves the will: its topic, its QoS, retained, and its text. The client id names the board to the broker, and must be different for every board.

```cpp
mqtt.publish(TOPIC_ONLINE, "online", true);
mqtt.subscribe(TOPIC_SET);
publishState();
```

On each connect the board says it is online, asks for commands, and says what the light is. The `true` at the end of `publish` is the retain flag.

```cpp
void onMessage(char *topic, byte *payload, unsigned int length) {
  String text;
  for (unsigned int i = 0; i < length; i++) {
    text += (char)payload[i];
  }
```

The library calls this for every message on a subscribed topic. The payload is bytes, not text with an end, so the loop copies exactly `length` of them.

```cpp
if (!mqtt.connected() && millis() - lastTryMs >= RETRY_MS) {
```

No `while` waiting for the broker: one try every 5 s, and `loop()` keeps running in between.

## Simulate

Run it. The serial monitor asks for the broker password. The check types `den-broker-1`, the simulated broker's password, and the board keeps it. The board connects and publishes `online`, then the light's state, `off`. The check then publishes `on` and `off` to `den/light/set`: the LED follows each one, and the board answers on `den/light/state`. Run it again with a wrong password and the board prints `Broker said 5`, the broker refusing it, and tries again every 5 s.

### Scene: timing (pins: IO23, from_ms: 0, to_ms: 4500)

IO23 over the check's run: the check publishes `on` at 3 s and the LED lights, then `off` at 3.5 s and it goes out.

The simulator runs your code, not the real chip: the Wi-Fi and the broker are simulated. The check watches `den/light/#` for `online`, `off`, `on` and `off` from the board, in that order.

## Build

Install the PubSubClient library from the library manager. The broker is a small program on a computer or hub in the home, with a user `den` and a password you choose. Change `BROKER` to its name or address, flash the lesson, open the serial monitor at 115200 baud and type the password once.

Watch `den/light/#` with any MQTT tool on a computer or phone, and publish `on` and `off` to `den/light/set`. Pull the board's USB cable: about 20 s later the broker publishes `offline` on `den/light/online`.

- `Broker said -2` means the board could not reach the broker at all: check its address and that it listens on port 1883.
- `Broker said 4` or `5` means the user name or password was refused.
- Two boards with the same client id keep knocking each other off the broker: give each its own.

## Try it

Three changes: a button that switches the light and keeps the broker in step, brightness over a second topic, and a knob that publishes only when it moves. The button and the knob each need their own circuit.

## Done

You connected the board to a broker, switched the LED from a message, published its state retained so the broker always knows it, and left a will so the home learns when the board has gone. The password stayed out of the sketch, and the board reconnects without blocking. Next, Bluetooth LE, where a phone talks to the board with no network at all.
