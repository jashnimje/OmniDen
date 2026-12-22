# Projects, the Final Board and the Editing Tools

> Status: approved, 2026-12-22, and being built. Adds projects to the Make tab, takes a circuit from the breadboard to a perfboard, stripboard or printed circuit board, and gives the workbench the editing tools of a full editor. Builds on the workbench in learn-and-simulate-design.md, the Make tab in home-make-run-design.md, the circuit format in `packages/omniden_sim/FORMAT.md` and the rules in ui-system-design.md.

## Problem

The workbench builds and runs one circuit, and a lesson teaches one idea. Nothing holds the rest of a build: what it is for, what it must do, which parts are on the desk and which must be bought, the code as it changed, the tests that prove it works, the photos and notes taken along the way, and what is left to do. A maker keeps all of that in their head or in a notebook, and the circuit in the app knows nothing about it.

A breadboard is also where a build stops. Once the circuit works, a maker wants it on a board that does not fall apart: a protoboard soldered by hand, or a printed board from a fabricator. Today they redraw the circuit in another tool, pick footprints by guesswork, and find the mistakes when the boards arrive. The most common ones are a pinout that does not match the part, a track too thin for its current, a ground fill that never filled, and files the fabricator rejects.

The workbench editor itself has the basics (two tools, layers, undo with named steps) but not what people expect from the editors they already know: a history to jump back through, versions to compare, selecting everything like this one, aligning parts, rulers and guides, a command search, notes on the canvas and reusable blocks.

## Requirements

1. A maker can take an idea to a finished, working device in one place: plan it, wire it, code it, prove it in the simulator, prove it on the real board, make it permanent, and add it to the home.
2. What a project must do is written down as requirements, and each requirement can be checked, first in the simulator and then on the real board, with the same check.
3. A project always shows which parts are on hand, which must be bought, what they cost and where to order them.
4. A circuit is drawn once. The breadboard, the schematic, the perfboard and the printed board are views of it, they never disagree about what is connected, and the person always knows which view may change what.
5. A first printed board ordered from the app is right first time for the common maker mistakes: a footprint matches its part's pins, a track carries its current, every connection is routed, the ground fill fills, and the files open at a fabricator.
6. The fabrication files are standard ones any fabricator accepts, and the app never needs an account with one.
7. Every editing tool works by touch and by mouse and keyboard, each gesture has one meaning in each tool, and every hidden gesture has a visible path.
8. Every action is a core API command with a CLI verb, and everything a project holds survives a backup, an export and an import.
9. Everything works offline on all five platforms, except flashing where the platform parity table already says otherwise.

## The shape of it

```mermaid
flowchart LR
  P["Plan: goal, requirements, parts"] --> B["Breadboard: wire it"]
  B --> C["Code: versions"]
  C --> S["Simulate: checks pass"]
  S --> R["Real board: flash, same checks"]
  R --> F["Final build: perfboard or PCB"]
  F --> H["Done: in the home, shared"]
  L["A lesson or a sample"] --> P
  H --> LS["Turn it into a lesson"]
```

A project is a record in the home's engine that points at one circuit document and adds everything around it. The maker engine (maker-engine-design.md) runs a project's circuit and program the way it runs a lesson's, and the fabrication outputs here register with it as exporters. The circuit document is the workbench document that already exists, with new keys for the schematic, perfboard and printed board layouts, so the format stays at version 1.

## Projects in Make

### Where projects live

| Decision | Option | Verdict |
| --- | --- | --- |
| Where projects sit in the app | A Projects section in front on Make, under Continue, with New project | [Approved]: a project is the main thing a maker comes back to, one tap from launch |
| | Inside the workbench list | [Rejected]: a project is more than a circuit, and the list would mix quick tries with builds |
| Loose circuits | The workbench list stays, as Circuits, for quick tries. "Make a project of this" in the bench's More menu moves one into a new project | [Approved] |
| | Every circuit is a project | [Rejected]: a quick try does not need a goal, parts or a log, so every try would leave an empty project behind |
| Where the data lives | In the engine database for the whole home, with photos as files beside it, the same way lesson progress and circuits are kept | [Approved]: the CLI, the hub, agents and backups all see projects |
| | As app files | [Rejected]: the CLI could not see them, and checks would need logic in the app |

Continue on Make shows the last project touched with its next step, beside the next lesson.

### What a project holds

- **Goal:** one sentence, such as "Turn the porch light on when someone walks up after dark".
- **Requirements:** a short list of things it must do, each written plainly ("The light comes on within one second of motion", "It stays off in daylight", "It runs from a 5 V supply"). Each can have a check that runs in the simulator and on the board.
- **Board and parts:** the board and every part with a count, marked Have or Need, a price, a supplier and a note. The list fills itself from the circuit: a part placed on the bench appears here, and a part listed here and not yet placed shows as "not in the circuit yet". The total cost and the cost of what is still needed sit at the top.
- **Circuit:** the one circuit document, with its views (breadboard, schematic, perfboard, printed board).
- **Code:** the sketch, with numbered versions. A version is saved when the maker saves one, before every flash and when a check first passes. A version is never overwritten, and the version that passed the checks and the version on the real board are marked.
- **Tests:** one per requirement that has a check, with its last result in the simulator and on the real board.
- **Tasks:** a checklist. A new project starts with the tasks of its stages ("Wire the motion sensor", "Write the code", "Checks pass in the simulator", "Flash the real board") and the maker adds their own.
- **Build log:** dated entries, each with notes and photos. The app adds a line by itself at each milestone (the first passing check, a flash, a version, a fabrication export), and the maker adds the rest.
- **In your home:** the Omni Den device the board becomes.

### The parts on hand

Lessons already mark a part as had or missing from the set of part kinds the learner says they own (`learn.kit`). Projects need counts and prices, so that set becomes one parts list for the home.

- [Approved] **One parts list for the home, with counts.** "My parts" holds each part kind with how many are on hand, and optionally a price and supplier. Lessons read it as they read the kit today (a part is had when the count is above zero), and a project reads it for Have and Need. Marking a project's parts as bought adds them to My parts.
- [Rejected] **A parts list per project.** Simpler to build, but the same resistor would be counted in every project, and a lesson could not see it.
- [Rejected] **Reserving parts for a project.** Inventory software does this, and it suits a stockroom. For one maker it adds a step every time without changing what they buy.

The order list groups what is still needed by supplier, with a count, the price and the total, and exports as a CSV with one row per part (the supplier's part number, the count, the description), the column shape common cart and order tools read.

### Tests from requirements

A requirement's check reuses the lesson check kinds (`lessons/FORMAT.md`, Checks): serial lines, a plotted value in a range, a meter reading, pin behaviour, a fetched web page, an MQTT message, a display's text, or a manual tick. The project's Test page writes them as sentences, the way the automation editor writes rules: "When the motion sensor sees someone, pin D5 goes high within 1 s", with each underlined word a choice.

1. **In the simulator:** Run tests runs every check on the circuit and the code version chosen, with the steps the check needs (press a button, set the light level, move a hand in front of the motion sensor), and lists each as passed or failed with what was seen.
2. **On the real board:** after a flash, the same checks run against the board. Serial, plot and pin checks read the serial port as `omni learn verify --board` does today. Web and MQTT checks fetch the board's page and listen on the broker from the engine. A meter, display or manual check asks the maker to read the meter or look, and tick.

A requirement with no check is allowed, and stays "not checked" in the list, so the plan can be written before the checks are.

### Starting a project

New project offers four starts, with Blank as the default:

- **From a lesson:** the lesson's circuit, sketch, parts and goal, and its check as the first requirement's test. Start a project from this lesson sits on the lesson's Done section.
- **From a sample:** the sample's circuit and program, on the board the sample runs on.
- **From a file:** a circuit file, a diagram.json or a project export.
- **Blank:** the board used last, an empty breadboard, and the goal to fill in.

### The flow

The project page shows the stages in a step bar under its title: Plan, Breadboard, Code, Simulate, Real board, Final build, Done. A stage is done when its tasks are ticked, and a stage never locks the next one, so a maker can jump to the code first. In front, the page shows the next step as one card ("Next: wire the motion sensor", "3 of 4 checks pass in the simulator: see why the last one fails"), then one row per part of the project, each opening its own page. That keeps the common job in front and the rest one step behind it.

1. **Plan:** the goal, the requirements and the parts, with the cost.
2. **Breadboard:** the workbench on the project's circuit.
3. **Code:** the program pane, with its versions.
4. **Simulate:** Run tests, until every check passes. The wiring checks run here too, and a danger is listed before anything else.
5. **Real board:** the wiring list for the bench, flash, the same tests on the board, with the simulated and real serial output side by side (W7 in learn-and-simulate-design.md).
6. **Final build:** perfboard, stripboard or printed board, then the files and the order checklist.
7. **Done:** add it to the home, share it, or turn it into a lesson.

### Home integration

A finished project becomes an Omni Den device in one of two ways:

- [Approved] **The Omni Den firmware with the project's parts set up from the circuit.** The board firmware already names its pins at runtime, so "Add this to your home" flashes it and sets up every part the circuit has, on the pins the circuit uses, in one step. The project's requirements that are behaviour ("on when motion after dark") are offered as automations. It needs no code and works for every part the firmware already supports.
- [Approved, later] **The project's own sketch, joining the home through a small Omni Den library.** For a build whose logic must run on the board itself (fast timing, no network), the firmware's core, which is plain C++ with no heap, becomes a library a sketch includes to report its values and take commands. Sized at 2 weeks of firmware work, after projects ship.
- [Rejected] **Only the own-sketch path.** Every project would need code to join the home, even one that the firmware already runs.

### Export, sharing and backup

- **Backup:** projects, My parts and the photos are in the home backup. Photos are kept at a long side of 2048 pixels, and Backup shows their size with a switch to leave them out.
- **Export:** one zip with the project file, the circuit file, a diagram.json of the circuit, every code version as a numbered folder, the build log as markdown with its photos, the parts list and order list as CSV, and the fabrication files when there are any. A README is written from the goal, the requirements and the log, so the folder can be published as it is.
- **Import:** the same zip opens as a new project. A project shared by someone else opens untrusted, as an automation from an agent does: the code is not flashed and the checks do not run until the maker opens it once.
- **Licence:** Share asks once which licence to publish under, with three choices: an open hardware licence, a share-alike licence, or public domain. The default is none chosen, so nothing is published under a licence the maker did not pick.

## One circuit behind every view

### What each view may change

```mermaid
flowchart LR
  BB["Breadboard: makes and removes connections"] --> N["The connections, worked out from the bench"]
  N --> SC["Schematic: draws them"]
  N --> PF["Perfboard and stripboard: lays them out"]
  N --> PCB["Printed board: lays them out in copper"]
  classDef new fill:#bbdefb,stroke:#1565c0,color:#0d47a1,stroke-width:2px
  class N new
```

The connections are worked out from the bench drawing today (FORMAT.md, The nets come from the drawing). Each view is given one job:

| View | May change | May not change |
| --- | --- | --- |
| Breadboard | Parts placed and removed, wires, seats, values | |
| Schematic | Where each symbol sits and how its lines run | Connections |
| Perfboard and stripboard | Where each part sits on that board, wire links, solder bridges, strip cuts | Connections, parts added or removed |
| Printed board | Footprint places and sides, tracks, vias, fills, the outline, holes, text, keep-outs | Connections, parts added or removed |

A part's values (a resistor's ohms, an LED's colour) belong to the part, so selecting it in any view shows the same properties and a change shows in every view. A part that joins anything is added on the breadboard. Mounting holes, text, keep-outs and the outline belong to the printed board and are added there.

- [Approved] **Connections are made on the bench only, and every other view lays them out.** It is the rule the workbench already follows, one place is the truth, and a beginner never has to ask which view to edit. The bench also takes wires from pin to pin with no breadboard, so a maker who never uses a breadboard still wires there.
- [Rejected] **Any view may make connections.** It is the most flexible, and the tool that does it is known for views that disagree, parts that move by themselves and files that its own experts repair by deleting a view's wires and drawing them again.
- [Rejected] **The bench and the schematic both make connections.** Two places of truth, and the simulator would have to decide which one it runs. When schematic editing comes (learn-and-simulate-design.md, Later), a wire drawn in the schematic is written as a bench wire between the two pins, so it keeps one truth.

### Keeping the views in step

A change to the connections reaches the other views at once. In the perfboard and printed board views, a connection with no copper yet shows as a thin straight line from pad to pad (the ratsnest), and a status line says "2 of 9 connections still to route" or "Every connection is routed".

When the bench changes a connection that copper already carries, the copper is not changed behind the maker's back. The view shows a "Changes since this board was laid out" list, each with its fix: "D5 now goes to the relay, not the LED: this track joins the old net. Remove it", "New part: Resistor 3, placed beside the board". Remove and Place do one change each, with Undo, and Fix all does them together.

- [Approved] **Live, with a list of changes for laid-out copper.** New connections and new parts appear at once, and copper that no longer fits is listed with its fix, so nothing is lost and nothing changes unseen.
- [Rejected] **An explicit Update step, with a preview of the changes.** Safe, and it is how desktop board editors work, but a beginner forgets it and lays out a board against an old circuit.
- [Rejected] **Silent live sync that moves and deletes copper.** Nothing to learn, and routed work disappears with no record.

### The schematic

The schematic stays drawn from the document, as today. The maker may move a symbol, and its lines follow. Those places are kept in the document (`schematic` in the circuit file), so a moved schematic stays moved. Tapping a symbol selects the same part in every view.

## The final board

### Which board to make

Final build offers three ways to make the circuit permanent, each a view of the same circuit:

- **A breadboard-pattern protoboard.** A soldered board whose holes and strips are laid out exactly as a half breadboard's, so the parts and wires move across hole for hole with no new layout. It is the first choice for a circuit on a half breadboard.
- **Stripboard or plain perfboard.** A grid of holes, with copper strips or single pads.
- **A printed board** from a fabricator.

### Perfboard and stripboard

- **Laid out from the breadboard.** The layout starts from the breadboard: the same parts in the same order, on the board size picked (with presets for the common sizes and any size typed). On a breadboard-pattern protoboard the layout is the breadboard's exactly.
- **Cuts at holes.** A stripboard cut is made at a hole, as makers do with a spot-face cutter, and a cut hole takes no lead. Tap a hole on a strip with the Cut tool to cut it, and again to join it.
- **Links and bridges.** On the top, a wire link joins two holes, drawn as on the bench. On plain perfboard, a solder bridge joins two neighbouring pads, and a bare wire on the underside runs along a row of pads.
- **Checks.** Every connection is joined, no strip or bridge joins two connections ("This strip joins 5V and GND: cut it at hole F12"), no lead sits in a cut hole, and no part overlaps another. Each comes from the same worked-out connections as the bench.
- **Seen from below.** "Copper side" flips the view to show the board as it is soldered, mirrored, because placing a cut on the wrong side of a mirrored board is the classic mistake. The cuts and bridges are drawn in both views.
- **To print.** A page at 1:1 with the top and the copper side, the cut holes marked, and the parts listed in the order to solder them, lowest first.

### Footprints from our part models

Each of the 24 part kinds gets a footprint: the pads and holes a part's leads go through on a board. Footprints are drawn in-house from the same lead spacing the bench already uses, so a part sits on a board as it sits on the breadboard.

- **Pads and holes:** a resistor or diode 0.4 inch apart (0.3 and 0.5 inch offered), an LED 0.1 inch, a tactile button 0.2 inch by 0.25 inch, a 12 mm buzzer 0.3 inch, and headers at 0.1 inch. A standard lead takes a 0.8 mm hole in a 1.6 mm pad, and a header pin a 1.0 mm hole in a 1.7 mm pad. Pin 1 is a square pad.
- **Modules on headers:** the motion sensor, the distance sensor, the OLED, the relay module and the other modules get a header row that matches their pins, with their outline on the silkscreen.
- **The board itself:** the Nano, the ESP32 boards and the Pico W sit on two rows of female headers, so the finished board takes the same development board the breadboard used. An Uno project can be laid out as a shield: the Uno's outline and header places, so the board plugs on top of it.
- **Polarity:** the LED's flat side, the diode's band, the capacitor's + and pin 1 are on the silkscreen, outside the pads so the solder mask cannot hide them.
- **Pinouts that vary:** a transistor's three legs come in more than one order between makers. Its footprint prints the pin names on the silkscreen, and the first time one is placed the board view asks the maker to check the order against the part in their hand.
- **Where it lives:** in the part definition, as a `footprints` key in each part's file (maker-engine-design.md, Core abstractions), with the first footprint the default and the others offered. Until parts move to data files (W3 in learn-and-simulate-design.md), a footprint table keyed by kind sits beside the catalogue, and W3 moves it into each part's file.

- [Approved] **Development boards and modules on headers first, through-hole parts only.** Every part in the kit and the lessons is through-hole or a module, and a maker solders them by hand.
- [Approved, later] **Surface-mount parts and a bare chip in place of the development board.** Both need parts the simulator does not model (regulators, crystals, the USB chip) and assembly at a fabricator.
- [Rejected] **Footprints from a large open library.** Thousands of footprints with no link to our part models, so nothing would check that a footprint matches the part's pins, which is the mistake this design exists to stop.

### The printed board editor

- **Outline:** a rectangle by default, sized to fit the parts with a margin, with the width and height typed in mm or inches, rounded corners, and the Uno shield shape. A custom outline drawn from points comes later.
- **Layers:** one or two copper layers, two by default.
- **Placing:** each footprint starts beside the board. Place for me puts them on the board grouped by what they join, the same way the bench lays out a circuit from nets. A drag moves a footprint, Rotate and Flip work as on the bench, and Flip to the other side moves it to the bottom.
- **Routing:** the Track tool works like the Wire tool. Tap a pad to start, tap to add bends, tap the target pad to finish. The track runs straight and at 45 degrees, and walks around pads and tracks of other connections as it is drawn, so it never joins the wrong one. A track that cannot get past shows where it is blocked. Pushing other tracks aside comes later, once walking around is proven on touch.
- **Vias:** Switch layer while a track is being drawn drops a via (a 0.4 mm hole in a 0.9 mm pad) and carries on, on the other side.
- **Ground fill:** "Fill ground" fills both sides with the ground connection, leaving the clearance from everything else, with thermal spokes on the pads so they can be soldered. A fill that did not fill says why: no outline, nothing of that connection inside it, or an island cut off from the rest.
- **Track widths from current:** each track takes the width its connection needs. Signals start at 0.25 mm. The supply and ground start at 0.5 mm. A connection whose current in the simulator needs more gets more, from the current the simulator measured.
- **Keep-outs:** an area where no copper or no part may go. The ESP32 boards come with one under the antenna.
- **Mounting holes:** M3 holes (3.2 mm) in the corners by default, 4 mm from each edge, which the maker can move, remove or add to.
- **Silkscreen:** each part's name and value, placed by its footprint and moved by the maker, plus text with the Text tool, the project's name and revision, and an optional logo picture.
- **Preview:** the top and the bottom drawn as they will be made (mask colour, copper, silkscreen), and each layer on its own. The 3D view comes with the enclosure hints.

- [Approved] **No autorouter in the first release.** A maker's board has a few dozen connections, hand routing with walk-around is what experienced makers use, and the routing teaches the board. A permissively licensed open autorouter exists, and is a later option.
- [Rejected] **A copyleft autorouter as a separate program on the desktop or the hub.** It keeps the licence apart, but adds another runtime to install, cannot run on a phone, and routes boards this small no better than the maker.

### Design rule checks

The checks run as the board changes, the way the wiring checks run on the bench, and list every finding with the place lit. Each says what is wrong, why it matters, and the fix, in one or two lines:

- **Short:** copper that joins two connections. "This track touches the 5V fill: it joins 5V and GND."
- **Not routed:** a connection with no copper.
- **Track too thin for its current:** the simulator's run of the project's tests gives each connection's peak current, and the check works out the width it needs for a 10 C rise on 1 oz copper (the IPC-2221 curve: 0.30 mm for 1 A, 0.78 mm for 2 A on an outer layer). "The motor supply carries 1.2 A in the simulation. At 0.25 mm the track would warm about 20 C. 0.4 mm keeps it under 10 C."
- **Too close:** track to track, track to pad, copper to the board edge (0.5 mm by default, never 0), copper to a mounting hole.
- **Too small for the fabricator:** a track, a gap, a hole or the copper ring around a hole below the rules picked.
- **Ground fill:** an island with no connection, a pad with too few thermal spokes.
- **Placement:** a part off the board, two parts overlapping, a part in a keep-out, copper under the ESP32's antenna.
- **Silkscreen:** text on a pad, a polarity mark under the mask.
- **Pinout to check:** a transistor whose leg order has not been confirmed.

The electrical checks from the bench stay on in every view, since the connections are the same. A board with an open danger (a short, an LED with no resistor) can still be laid out, and the danger stays first in the list.

The rules come from a preset, with "Standard" as the default: 0.2 mm tracks and gaps, a 0.3 mm smallest hole and a 0.25 mm copper ring around a plated hole, which the common low-cost fabricators all accept. "Fine" (0.15 mm and 0.2 mm) and "Typed in" are one tap away, and a rules file can be loaded.

### Outputs

Export for manufacturing writes, from our own Dart code:

- **Gerber files**, the extended format with attributes, one per layer: copper top and bottom, solder mask top and bottom, silkscreen top and bottom, and the outline. The common three-letter layer extensions are used (.GTL for top copper), the ones most fabricators read. Each file carries the project's name and revision, so a set from Rev A can never be mixed with Rev B.
- **Drill files** in the Excellon format, in mm, plated and unplated holes apart.
- **The parts list** as CSV: the reference (R1), the value, the footprint, the count, and the project's supplier and price.
- **The placement list** as CSV: the reference, X and Y in mm from the board's lower left corner, the side, and the rotation counter-clockwise, for a fabricator that solders the parts on.
- **An assembly sheet** as a PDF: the board drawn with every reference, the parts table, and the order to solder them, lowest parts first.
- **A zip** of the Gerber and drill files with a short readme listing what each file is.

A viewer opens the zip and draws each layer by reading the files back, so the maker sees what the fabricator will see. It opens Gerber zips from elsewhere too.

- [Approved] **Our own writers.** The formats are open and small for through-hole boards, and our writer can be tested against an independent reader.
- [Rejected] **Porting an open writer.** The permissive ones are in Python and JavaScript, so either is a port anyway, with its notices to carry.

### The order checklist

Before the maker sends the files, Order shows one checklist: the design rule checks clean, every connection routed, the board size and the number of layers, 1.6 mm thickness, 1 oz copper, a lead-free finish, the mask colour, the quantity, the rules preset the board was checked against, and the zip ready. Then Share the zip, and Open the fabricator's page, a web address the maker saves once.

- [Approved] **The app writes the files and hands them over.** Nothing to sign in to, no payment, and nothing about the maker leaves the device until they send it.
- [Rejected] **Ordering inside the app.** It needs an account with a fabricator, payment, and a network service the app talks to, which breaks the local-first rule.

### Enclosure hints

Once the board is laid out, Enclosure gives:

- the inside size a box needs: the board plus 3 mm a side, and the height of the tallest part plus the standoffs;
- standoff heights and the mounting hole places;
- openings where a connector meets an edge (the development board's USB socket, a supply socket), with their size and height from the board;
- a 3D view of the board with each part as a box of its real size;
- the outline as SVG and DXF, the board as a 3D model file, and a simple two-part box with standoffs and the openings as an STL to print.
- a note, for any project that switches mains, that mains wiring needs its own closed section of the box, linked to the lesson that teaches it.

### Phone and desktop

Every part of the final build runs on every platform, on the same Dart code. What is comfortable differs:

| Job | Phone | Tablet and desktop |
| --- | --- | --- |
| Perfboard and stripboard layout | Good: parts on a coarse grid, cuts by tap | Good |
| Placing footprints, Place for me, ground fill, checks, outputs, order | Good | Good |
| Routing a small board (up to about 30 connections) | Good, with the magnifier and walk-around | Good |
| Routing a dense board | Works, slowly | Comfortable, with the mouse and keys |
| Reading the 3D view and the enclosure hints | Good | Good |

## The editing tools

The tools come from what the best image, vector and design editors do well, rewritten for a circuit. One rule from the workbench holds for every one of them: each gesture has one meaning in each tool, and every change is something the person meant and could see before it landed.

### The tool bar

| Tool | A tap | A drag | Key |
| --- | --- | --- | --- |
| Move | Selects | Moves a part, or pans on empty space | M or V |
| Wire (Track on a printed board, Link on perfboard) | Starts or ends a wire on a pin or hole | Pans | W |
| Select | Adds to or takes from the selection | Draws a box. Held still first, a lasso | S |
| Hand | Says what is under the finger | Pans | H, or hold Space |
| Measure | Puts a point. The second point gives the distance in holes and mm, and on a printed board the gap between two copper items | Pans | U |
| Text | Puts a label, or opens a note | Pans | T |
| Cut (stripboard) | Cuts or joins a strip at a hole | Pans | X |

On a phone, the Move and Wire switch stays under the bench as it is, and gains a third segment, Tools, that opens a strip of the other tools. Picking one puts its name in that segment ("Move | Wire | Measure"), so the tool that is on is always named. On a desktop, the tools sit in a column at the side of the canvas with their keys, and Escape steps back one thing at a time as it does today.

- [Approved] **The two tools in front, the rest one tap away.** Move and Wire are what a person uses most, and they stay where people have learned them.
- [Rejected] **Every tool in one row on the phone.** Seven segments are too narrow for a finger at 48 dp and push the bar past the screen.

### Layers, extended

Layers (learn-and-simulate-design.md, Layers) gains:

- **Colour tags:** a colour on a row, from seven. "Select every item with this colour" and a filter by colour sit in the row's menu.
- **Areas:** a labelled rectangle on the canvas ("Power", "Sensors") with its own row, holding the items inside it. Moving the area moves them, and its row hides, locks or turns them all off. On a printed board an area can be a keep-out, which is shown on its row with a switch to turn the keep-out off for a moment without deleting it.
- **Per-view layers:** in the perfboard view, the parts, the links, the cuts and the copper side. In the printed board view, copper top, copper bottom, silkscreen top and bottom, the outline, holes, keep-outs, the ratsnest and notes. Each hides and locks. A long press on a layer's eye shows that layer alone, and a second long press shows all again.
- **Locked still edits from the panel:** a locked item cannot be moved on the canvas, and its name, colour and values can still be changed from its row and its properties, as before.

### History

The undo messages already name each step ("Undid moving Resistor 1"). History lists those steps, newest first, from the bench's More menu on a phone and as a panel beside Layers on a desktop.

- Tapping a step goes back to it in one move, undoing every step after it, and they stay in the list, faint, until the next edit. Tapping a faint step goes forward to it.
- The history is kept in the database with the circuit, as it is today, so it survives closing the app.
- On touch, a two-finger tap undoes and a three-finger tap redoes, each with the message naming the step. Both are shortcuts for the Undo and Redo buttons, which stay.

- [Approved] **One line of history, and versions for the alternatives.** An edit after going back drops the steps that were undone, as it does today. A maker who wants to keep a direction saves a version first.
- [Rejected] **Keeping each abandoned future as a branch to come back to.** Powerful, and two futures to explain in a list that a beginner reads in a glance.

### Versions and compare

- **Save a version:** a name and a note, from the More menu. Versions are also saved by themselves when the checks first pass, before every flash and at every fabrication export, so "the circuit that was ordered as Rev A" is always there.
- **Restore:** saves the current state as a version first, then restores, so a restore never loses anything.
- **Compare:** any two versions, or a version and now. A list of what changed (parts added, removed or moved, values changed, connections made or broken, code lines changed) and, on the canvas, the added parts and wires in green and the removed ones dashed in red. Tapping a line brings it into view.

### Selecting

- **Many at once:** with the Select tool, taps add and take away, and a box or a lasso selects what is inside it. On a desktop, Shift-click and a drag on empty space in Move do the same, as today.
- **Select all like this:** from a selection's menu, every item of the same kind, the same value, the same wire colour, on the same connection, with the same colour tag, or on the same layer.
- **Find:** a search at the top of Layers, and Ctrl or Command and F. It finds parts by name and value, connections by name ("GND", "D9 to LED 1") and pins ("D9"), brings the result into view and lights the whole connection in every view.

### Arranging

- **Align and distribute:** Arrange in the selection bar lines up the selection's left, centre, right, top, middle or bottom, or spaces it evenly, to the selection or to the item selected first.
- **On the breadboard,** a seated part moves by whole holes, so Arrange moves each to the nearest hole on the line. When that would put a leg in a different strip, it says which part and leaves it, because an arrange never changes a connection.
- **Duplicate again:** after Duplicate and a move, Duplicate repeats the same offset and turn, for a row of LEDs or a set of buttons.

### Snapping, guides, rulers and the grid

- **Snapping:** to the grid, to pins and pads, to guides, and to part edges on a printed board. On the breadboard a lead is in a hole or it is not, so snapping to holes is never off there.
- **Placing off the grid:** hold Alt on a desktop, or turn on Free in the selection bar on touch, while a part or a bend moves.
- **Guides:** lines that appear while a part moves slowly, where its edge or centre lines up with another part's. A fast drag shows none, so they do not flicker under a finger.
- **Rulers:** on the printed board and around the bench, in mm or inches, from the More menu. A guide is dragged out of a ruler, and Lock guides keeps them still.
- **Grid:** 0.1 inch by default, with 0.05 and 0.025 inch, and 1, 0.5 and 0.25 mm, in the view's settings. A printed board measures from its lower left corner.

### Commands and keys

- **Find a command:** Ctrl or Command and K on a desktop, and at the top of the More menu on a phone. It lists every bench command by its plain name with its key, recent ones first, and filters as the maker types. Some take a value on the same line: "Rotate 90", "Set to 4k7".
- **Keys:** ? shows every key. Changing the keys [Rejected for now]: the list is short, and a changed key would differ from every lesson's text.
- Every command in the list is a core API command with an `omni sim` verb, so the list is built from the command table and stays complete.

### Notes on the canvas

- A note is a comment and is never drawn. The Text tool's long press, or Add a note in a part's menu, pins one to a part or a spot. A note on a part moves with it.
- A note is open or done, and Layers lists notes in their own group with Show done.
- Notes never reach the fabrication files. Labels made with the Text tool do: on the bench as a label, on a printed board as silkscreen.
- A note can be copied into the build log with its place on the canvas.

### Blocks

A block is a few parts and their wires saved to use again, with the pins it leaves open to the rest of the circuit named. The first set ships built in:

- Power from USB: the board's 5 V and ground onto the rails, with a 100 uF capacitor
- LED with its resistor, the value worked out from the supply and the LED's colour
- Button with a pull-up
- Voltage divider, with its ratio typed in
- Level shift from 5 V to 3.3 V
- Transistor switch for a relay or motor, with its flyback diode
- 100 nF beside a chip's supply pin
- I2C pull-ups

Inserting a block asks which board pins to join it to, offering free pins that suit (a PWM pin for an LED that dims). Save as a block, in a selection's menu, saves the maker's own.

- [Approved] **A block is copied in, with a link to where it came from.** When the block changes, the circuit offers the update and shows what it would change. Nothing changes until the maker accepts.
- [Rejected] **Blocks as live copies that change when the block changes.** One edit to a block would rewire every circuit that uses it, unseen, which breaks the rule that every change is meant.

### By touch and by mouse

| Action | Touch | Mouse and keys |
| --- | --- | --- |
| Pick a tool | The Move and Wire switch, Tools for the rest | The tool column, or its key |
| Select many | Select tool, then taps, a box, or a lasso held still first | Shift-click, a drag on empty space |
| Select all like this | The selection's menu | The selection's menu, or right click |
| Align and distribute | Arrange in the selection bar | Arrange, or its keys |
| Off the grid | Free in the selection bar | Hold Alt |
| Undo and redo | The buttons, a two-finger tap, a three-finger tap | The buttons, Ctrl or Command and Z, and with Shift |
| Jump back in history | History, tap a step | History, click a step |
| Find a part or connection | Search at the top of Layers | Ctrl or Command and F |
| Find a command | The top of the More menu | Ctrl or Command and K |
| Measure | Measure tool, two taps | Measure tool, two clicks, or U |
| A note | Long press with Text, or a part's menu | T, then a click |
| One layer alone | Long press on its eye | Alt-click on its eye |

A screen reader gets every one of these as an action on the item, and the circuit description says the tool, the selection and each change, as it does today.

## Lessons and projects

### Lessons feed projects

- Start a project from this lesson, on each lesson's Done section, with the lesson's circuit, sketch and check.
- A project's tasks link the lesson that teaches each one when the maker has not done it yet ("Flash the real board: Uno lesson 1 shows how").
- The Good practice habits of the lessons the project's parts use become tasks the maker can tick at the Real board stage ("A flyback diode across the relay coil").
- A new track, **Make it permanent**, with six lessons in the same seven sections: soldering and a breadboard-pattern protoboard, stripboard with cuts, a first printed board, ground fill and track widths, the checks and ordering, and an enclosure. The soldering lesson planned for Every part, in depth becomes its first lesson. The lessons check with two new check kinds, `board` (the layout passes the design rule checks with every connection routed) and `cuts` (a stripboard joins exactly the circuit's connections).

### A project becomes a lesson

Turn into a lesson, in a finished project's Done stage, writes a lesson in the lesson format:

- the goal, board and parts from the project;
- the circuit and the code version that passed;
- the first requirement's test as the check, and the others as exercises;
- the build log's notes as a draft for Learn, and its photos for Build;
- a quiz with three empty questions, which the maker fills.

The lesson checker runs on it as on every built-in lesson, and it appears under Your lessons on Learn. Export writes it as a lesson folder, so a good one can be offered to the built-in tracks.

## Platforms

Each new feature becomes a row in the capability table in `platform_parity.dart`, which renders into platform-parity-design.md, so the paths below are tested like every other.

| Feature | Android | iOS | macOS | Windows | Linux |
| --- | --- | --- | --- | --- | --- |
| Projects: plan, parts, tasks, log, versions, export | Native | Native | Native | Native | Native |
| Photos in the build log | Native. Camera or gallery | Native. Camera or photos | Native. Pick a file or drop one | Native. Pick a file or drop one | Native. Pick a file or drop one |
| Circuit, code and simulator tests | Native. Dart simulator and interpreter | Native | Native | Native | Native |
| Tests on the real board | Native. USB host | Hub. The board on the hub | Native. Native serial | Hub. No COM ports in the app yet | Native. Native serial |
| Perfboard, stripboard and printed board layout | Native | Native | Native | Native | Native |
| Fabrication files and the viewer | Native | Native | Native | Native | Native |
| Sharing a zip | Native. Share sheet or save | Native. Share sheet or Files | Native. Save | Native. Save | Native. Save |
| 3D view and enclosure files | Native | Native | Native | Native | Native |
| Adding the finished board to the home | Native. Flash over USB | Hub. Flashed on the hub | Native | Hub | Native |

## Licences

The repo is MIT. Each piece considered for reuse was checked against its own licence file:

- **Shipped inside the app:** a polygon clipping library under the Boost licence for fills and clearances (no notice needed in a binary, credited anyway), a triangulation library under ISC for drawing fills, MIT-licensed 3D packages for the 3D view, and a public-domain (CC0) library of part 3D models, converted at build time.
- **Used in CI only, never shipped:** an Apache-licensed open Gerber and drill reader, as the independent check of our writer.
- **Not used:** the open-source desktop board editors and their checkers, routers and footprint generators, which are GPL, and the copyleft stripboard tools. GPL code cannot ship in an App Store app. The largest open footprint and 3D model library is CC-BY-SA with an exception for designs and generated files, so a user's boards would carry nothing, but shipping the library would be share-alike redistribution of a collection. Our footprints are drawn from our own part models instead. One open breadboard tool's part art is share-alike and claims share-alike on diagrams made with it, so none of it is used. Commercial footprint sites forbid redistributing their files inside software, so a maker may import one they downloaded, and the app does not fetch them.
- **The Gerber format:** its specification grants no licence to its text and asks implementers to conform and not to extend it. Writing conformant files is free, the specification text is not copied, and the format's trademark is credited in the notice file.

## Build plan

| Phase | Work | Size |
| --- | --- | --- |
| 1 | **Projects core.** The engine records and `project.*` commands with `omni project` verbs and agent policy entries. My parts with counts, Have and Need, the order list. Requirements with tests in the simulator and on the board. Code versions. Tasks, the build log with photos, simple named circuit versions. New project from a lesson, a sample, a file or blank. The project page, the step bar and Continue. Export, import and backup. Home integration through the firmware | 5 to 6 weeks |
| 2 | **Editing tools.** The tool bar with Select, Hand, Measure and Text. History with jumping. Versions with compare and restore. Select all like this, find, Arrange, Duplicate again. Snapping options, guides, rulers and grid settings. Find a command and the key sheet. Notes. Blocks with the built-in set. Colour tags and areas | 6 to 7 weeks |
| 3 | **Perfboard and stripboard.** The breadboard-pattern protoboard, stripboard and perfboard views, the Cut and Link tools, the checks, Copper side and the 1:1 print | 3 to 4 weeks |
| 4 | **The printed board editor.** Footprints for the 24 part kinds and the development boards, the outline, placing and Place for me, the ratsnest and the changes list, the Track tool with walk-around, vias, ground fill, the design rule checks with current from the simulator, keep-outs, mounting holes, silkscreen, the 2D preview | 10 to 12 weeks |
| 5 | **Outputs.** The Gerber and drill writers, the parts and placement lists, the assembly sheet, the zip and the viewer | 3 to 4 weeks |
| 6 | **Ordering and enclosure.** The order checklist and rule presets, the enclosure hints, the 3D view, the outline, model and box exports | 3 to 4 weeks |
| L | **The Make it permanent track**, six lessons, with the `board` and `cuts` check kinds | 3 weeks, alongside phases 4 and 5 |
| Later | Pushing tracks aside while routing, an autorouter, surface-mount parts, a bare chip in place of the development board, a custom outline, schematic editing, the Omni Den library for a project's own sketch (2 weeks) | sized when started |

Phase 1 ships first and on its own: it works with the workbench as it is, so the maker can start a project, plan it, wire it, code it, simulate it, flash it and log it in about six weeks. Phase 2 can run beside phase 3. Phase 4 needs phase 2's tool bar and Measure, and its footprints move into the part files when W3 lands. Phases 4 to 6 are about five months together, so the first board can be ordered from the app about seven months after phase 1 starts.

## How each phase is tested

Every feature ends with an automated test, so nothing needs a manual pass again. Engine commands have command tests, every screen has widget tests and goldens in light, dark, wide and 200 % text, every user flow has an integration test on the emulator, and CI holds a coverage gate.

1. **Projects core:** a command test for every `project.*` verb through the API and the CLI. A migration test for the new tables. A backup round trip that brings back every project, My parts and the photos. An export, import and export that gives the same files. Requirement tests run against a sketch that passes and one that fails each check. Have and Need follow My parts as counts change. The integration test starts a project from a lesson, adds a requirement, passes it in the simulator, adds a log entry with a photo from a fake picker, exports and imports.
2. **Editing tools:** a widget test per tool for each gesture in its table, so a tap and a drag mean what the table says and nothing else. History jumping gives the same document as the same number of undos. Compare lists exactly what changed between fixture versions. Every command in the command table appears in Find a command. Arrange on the breadboard never changes a connection, as a property test over random layouts. Each built-in block inserts with no wiring problem.
3. **Perfboard:** fixtures with a strip joining two connections, a missing cut, an open connection and a lead in a cut hole, each giving its finding. The breadboard-pattern copy keeps the connections equal for every lesson circuit. A golden of the 1:1 print.
4. **The printed board:** every footprint's pads match its part's pins, by name and count. A fixture board for each design rule check gives exactly that finding. A property test makes random bench edits and checks after each one that no copper changed its connection and every changed connection is in the changes list. The track tool never joins two connections. Every lesson and sample circuit, placed by Place for me and routed by a scripted run of the Track tool, passes every check.
5. **Outputs:** golden files for a set of boards. CI reads every output with an independent open reader and compares the copper it draws with our viewer's, pixel for pixel within a tolerance. The parts and placement lists have the right columns and rows. The zip holds every expected file, and each Gerber file carries the project's revision.
6. **Ordering and enclosure:** widget tests of the checklist in every state. The enclosure sizes for fixture boards. The box model export is a closed solid. Goldens of the 3D view.

## Risks

- A wrong fabrication file costs real money and weeks. The viewer reads back the files themselves, an independent reader checks every output in CI, and the checklist stands between export and ordering.
- Routing by finger may still be slow on a dense board. Walk-around routing and the magnifier are measured on a phone with the lesson boards before phase 4 is called done.
- A footprint that disagrees with the part in the maker's hand passes every check. Footprints are drawn from the same part models as the simulator, the varying pinouts ask to be confirmed, and pin names print on the silkscreen.
- The scope is large. Each phase ships on its own, and phase 1 is useful with nothing else.

## Decisions on the open questions

Both were settled on 2026-12-22.

1. **Fabricator presets [Approved] generic presets and a rules file.** The app ships Standard, Fine and Typed in, and imports a fabricator's published rules file. [Rejected] a named list: it names companies in the app and goes stale as their rules change.
2. **Order [Approved].** Projects phase 1 is built now, beside the engine's catalogue work in maker-engine-design.md, and the editing tools follow with the engine's sessions. The lesson tracks for the new boards (Pico, STM32, nRF52, SAMD and the rest) are built once their boards are in the catalogue, so each track starts from verified board data.
