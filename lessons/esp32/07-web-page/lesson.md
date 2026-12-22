---
id: esp32-07
track: esp32
number: 7
title: A web page on the board
plan: 26
board: esp32
goal: Serve a web page from the ESP32 that shows and switches an LED, reached by name as den-light.local from any browser on the same Wi-Fi.
parts:
  - {name: Red LED, kind: led}
  - {name: 220 Ohm resistor, kind: resistor}
safety: >-
  Every phone and computer on your Wi-Fi can open this page and switch the
  LED, with no password. Keep the board on your own network, never forward
  a router port to it, and do not let a page like this switch anything that
  matters, such as a lock or a heater.
datasheet: ESP32 datasheet, "Wi-Fi" in the functional description (station mode and the TCP/IP stack).
check:
  kind: web
  run_ms: 4000
  steps:
    - {at_ms: 2500, fetch: /on}
  url: http://den-light.local/
  at_ms: 3000
  contains: ["<h1>Den light</h1>", "The light is on."]
  prompt: >-
    On a phone on the same Wi-Fi, open http://den-light.local/ (or the
    address the serial monitor prints) and tap On. The LED lights and the
    page says the light is on.
quiz:
  - question: Who can open the board's page?
    choices:
      - Only the phone that set the board up
      - Anyone on the same Wi-Fi
      - Anyone on the internet
    answer: 1
    why: The page has no password, and every device on the home network can reach the board's address. The internet cannot, as long as no router port is forwarded to it.
  - question: Why does loop() call server.handleClient() and nothing slow?
    choices:
      - Requests are only answered when handleClient() runs, so a long delay keeps every browser waiting
      - handleClient() joins Wi-Fi
      - The page would show the wrong text
    answer: 0
    why: The server keeps each request until handleClient() comes round. A delay(5000) in loop() would make every page take up to five seconds to open.
  - question: After /on the board answers 303 with Location /. Why?
    choices:
      - The browser goes back to the main page, so a refresh opens the page instead of switching the light again
      - 303 means the light is on
      - The page would not load without it
    answer: 0
    why: A 303 tells the browser to open another address. The address bar then shows /, and refreshing it only reads the page.
---

## Learn

The board is on the Wi-Fi from lesson 6. Now it answers. A **web server** listens on **port 80**, the door every browser knocks on by default. A browser sends a **request** naming a **path**, such as `/` or `/on`, and the server sends back a **response**: a **status** number (200 for fine, 404 for no such page, 303 for go elsewhere), a **content type** that says what follows (`text/html` for a page, `text/plain` for plain text), and the body.

### Scene: web-request (path: /, host: den-light.local)

The browser asks den-light.local for the path `/`. The board answers with the status 200, the type `text/html`, and the page itself.

The WebServer library does the talking. Each `server.on("/path", function)` says which function answers which path, and `server.onNotFound` answers everything else with 404. A function answers with `server.send(status, type, body)`. The page itself is a string of **HTML**, the text with tags such as `<h1>` for a heading and `<a href="/on">` for a link that a browser draws.

Nobody wants to type an address such as 192.168.1.100. **mDNS** lets the board give itself a name on the home network: `MDNS.begin("den-light")`, and phones and computers find it at `den-light.local`. It needs no router setting. Any device on the network asks "who is den-light?" and the board answers with its address.

The page switches the LED with two links, `/on` and `/off`. Their functions set the LED, then answer 303 with `Location: /`, which sends the browser straight back to the main page. The address bar then shows `/`, and a refresh only reads the page rather than switching the light again.

### Good practice

- Anyone on the same Wi-Fi can open the page. Put nothing behind it that matters without a password and a design for it, and never forward a router port to the board.
- Call `server.handleClient()` on every pass of `loop()`, and keep `loop()` free of long `delay()`s, or every browser waits.
- Answer every path: a 404 for the ones you do not serve, so a mistyped address says so.
- After a link that changes something, send the browser back to the page with a 303, so a refresh does not do it twice.

### The deeper idea

A browser and the board talk HTTP over a TCP connection. The request is plain text: a first line such as `GET /on HTTP/1.1`, some header lines such as `Host: den-light.local`, and a blank line. The response is plain text too: `HTTP/1.1 303 See Other`, its headers such as `Location: /`, a blank line, and the body. The library writes all of that for you.

Using a link to change something is fine for a lesson but not how a careful page does it. A link is a GET request, and browsers are allowed to fetch GET links ahead of time to be quick. A page that controls something real uses a form that sends a POST request, which a browser never sends on its own.

## Wire

- IO23 -> 220 Ohm resistor -> LED long leg.
- LED short leg -> GND.

The same LED as lesson 1, 5.7 mA from a 3.3 V pin. The network needs no wiring: the board joins the network it saved in lesson 6.

## Code

```cpp
WiFi.begin();
while (WiFi.status() != WL_CONNECTED && millis() - startMs < JOIN_TIMEOUT_MS) {
  delay(100);
}
```

`WiFi.begin()` with nothing in its brackets joins the network the chip saved in lesson 6. The loop waits at most 20 s, then gives up with a message rather than waiting for ever.

```cpp
MDNS.begin(HOST_NAME);
server.on("/", showPage);
server.on("/on", []() {
  setLight(true);
  backToPage();
});
```

`server.on` ties a path to the function that answers it. `[]() { ... }` is a function with no name, written right where it is used. It suits a handler of two lines.

```cpp
page += lightOn ? "on" : "off";
server.send(200, "text/html", page);
```

The page is built fresh on each request, so it always shows the light as it is now.

```cpp
server.handleClient();
```

Every request waits until this runs, so `loop()` does almost nothing else.

## Simulate

Run it. The serial monitor prints the board's address and its name, den-light.local. In the simulator's browser, open `/` and the page says the light is off. Open `/on`: the LED lights and the browser lands back on the page. Try `/nope` for the 404.

### Scene: timing (pins: IO23, from_ms: 0, to_ms: 4000)

IO23 over the check's run: low until the check opens `/on` at 2.5 s, then high. At 3 s the check opens the main page by its name and wants the heading and "The light is on."

The simulator runs your code, not the real chip: the browser and the network are simulated.

## Build

The WebServer and ESPmDNS libraries come with the ESP32 boards package. Flash the lesson and open the serial monitor at 115200 baud. It prints the address. On a phone or computer on the same Wi-Fi, open `http://den-light.local/` and tap On and Off.

- If it prints "No Wi-Fi", the board has no saved network: flash lesson 6 once and set it up, then flash this lesson again.
- Some phones do not look up `.local` names. Use the address the serial monitor prints instead.
- If the page never opens, check the phone is on the same network, not a guest network or mobile data.

## Try it

Three additions to the page: a status a program can read, the knob's voltage on the page, and a visit count. The knob needs its own circuit.

## Done

You served a page from the board, answered each path with its own function and a 404 for the rest, sent the browser back after a switch, and gave the board a name on the home network. You know who can reach it and why that matters. Next, MQTT, where the board talks to a broker that the rest of the home listens to.
