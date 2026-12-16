# A Single UI System for Every Screen: Tokens, Components and Page Shapes

> Status: proposed, 2026-12-10. Audit of every reachable screen and every design component, for tokens and spacing and also for hierarchy, grouping, labels, information architecture, interaction, states, accessibility and wide layouts. Screens were walked on a phone emulator (dark and light), at tablet width and on the desktop build, plus a source count of `packages/omniden_app/lib/ui/**`. Builds on `docs/ui/design-v2.md`, `docs/ui/page-templates.md` and `lib/ui/design/`. Visual refinement added 2026-12-15 from a fresh capture of the app. No code changed for this doc.

Paths below are relative to `packages/omniden_app/lib/ui/` unless they start with `docs/` or `test/`. Screenshot names refer to the audit set listed in the appendix.

## Problem

The app already has a design layer that most screens use. Of the 133 screen files, 125 are built on one of the eight templates (`TabPage`, `ListPage`, `DetailPage`, `FormPage`, `EditorPage`, `SheetTemplate`, `showPickerSheet`, `StepFlow`), and `OmniListRow` (377 uses in 118 files), `OmniSectionHeader` (193 uses in 85 files) and `OmniButton` (143 uses in 70 files) carry most rows, headings and buttons. Raw numbers are rare. The screens still look uneven, because the design layer fixes the parts but not the space between them, and because the same job has several looks.

### Top issues by user impact

Ranked by how much each one stops or confuses a person using the app, worst first. Severity uses four levels, used again in the per-page findings: **blocks use** (a person cannot do the job), **looks broken** (the job works but the screen reads as unfinished), **inconsistent** (the same job looks or behaves differently elsewhere), **polish**.

1. **Blocks use. Seven finished pages cannot be reached.** The speaker page (in `media/`), the LED strip page (its own folder, opened by an unused open function), the media server library (`media/library/library_page.dart`), the cast sheet (`showCastSheet`), the TV mirror (`tv/tv_mirror.dart`), moving scenes (`lights/moving_scenes_page.dart`) and music sync (`lights/music_sync_page.dart`) are built and covered by tests, but no screen in `lib/` constructs them. The IR remote page opens only once, straight after adding a remote (`ir/ir_add_page.dart`). From the Devices list, every one of these devices opens the generic device page instead, because `devices/open_device.dart` routes only TVs, boards, tags and sensors to their own pages.
2. **Blocks use. The generic device page shows unfinished controls.** For two other TV makes and the media centre driver, all of which carry a `dpad_remote` capability, `devices/capability_control.dart` draws the remote as a `Wrap` of raw outlined buttons, 6 dp apart, labelled with the engine's key names. For the two TV makes those are the default parameter values in `omniden_engine` `capability.dart`, all lowercase: "up", "down", "left", "right", "ok", "back", "home". The media centre's own list is capitalised but still raw ("Select"). The hero above is a large card that says only "On" (`DevicePage._heroTitle` returns `'On'` when there is no level and `_heroSubtitle` is null when there is no room). A `text_command` capability draws a raw field and a bare send icon, and a `sensor` capability draws a dense `ListTile` unlike every other row. The weather device opens this generic page first and then needs a second tap on "The weather" to reach its own page (`devices/smart_home_sections.dart`).
3. **Looks broken. An automation started from somewhere else asks to discard work nobody did.** Opening the editor with a prefilled rule (from a device page's "Make an automation with it", the sensor page's "Make an automation from this", the tag's "Do something when scanned", an idea card or a typed request) marks the draft unsaved at once (`rule_editor.dart` `initState`, "A template's rule is new work the user has not kept yet"), so going straight back asks "Discard this new automation?" when the user changed nothing.
4. **Looks broken. "Not answering" is shown three ways, and repeated on the same page.** The light page says it in the hero, again in a red banner, then offers a full-width ghost Try again and a flat row (`light-page-dark`). The board page puts a text-button Try again and a raw IP address inside the hero and breaks "Wi-Fi" across two lines (`board-dark`). Home lists it as a row inside a card (`home-dark-4`). The eye lands on the red twice and on the recovery action last.
5. **Inconsistent. The gap before a section changes from screen to screen.** The NFC tag page puts "When scanned" about 12 dp under the button above it (`tag-dark`). The phone page leaves about 48 dp above "Controls" (`phone-dark`). The sample page puts "Board" about 10 dp under a paragraph and about 40 dp above "Simulator" (`sample-detail-dark`). The cause is in the design layer: `OmniCard`, `OmniHeroCard` and `OmniDisclosure` each add 12 dp below themselves, `DetailPage` adds 12 dp after the hero, and `OmniSectionHeader` adds 12 dp above itself only when it has no action. Pages then add their own `SizedBox`. Without a steady rhythm the reader cannot tell which blocks belong together.
6. **Looks broken. Subtitles are cut off at normal text size.** The device driver name with "not answering since 3 Dec 4:0…" on Devices (`devices-dark`), "Every light at once, with its name, room a…" on Add (`add-dark`), and cut subtitles on Alerts, Backup and Places (`settings-alerts-dark`, `settings-backup-dark`, `settings-places-dark`). `OmniListRow` defaults `subtitleLines` to 1 with an ellipsis below 130 % text, so the useful half of the line (since when) is the half that is lost.
7. **Looks broken. The setup flow's step bar and body.** On "Set up your home" the bar holds a text-link Back, an outlined Skip and a filled primary whose label wraps to two lines, so the three are different heights, and the body under the heading is empty (`onboarding-setup-dark`).
8. **Inconsistent. The new TV remote puts everything in front.** The remote now shows a D-pad and Touchpad switch under the Remote, Apps and Screen switch (two stacked segmented controls), fifteen keys in five rows, a typing field, an app row, a setup card and five disclosures (`~/scratch/tv-shots/remote-dark.png`, `adb-only-pair-remote-light.png`). `docs/ui/design-v2.md` asked for the D-pad and six large keys in front and the rest behind More buttons. Power is in the header and again as a key. The setup cards ("Turn on network debugging", "Pair the remote too") are a third banner style with a bold first line and an outlined button, and the unpaired page shows two calls to action at once (Pair, then Set up network debugging) (`not-paired-light.png`). Key faces mix icon only, word only and icon with word, and the play or pause glyph draws at about half size (`tv-dark`, `remote-light.png`).
9. **Inconsistent. Four list styles do the same job.** Devices draws flat rows with dividers (`devices-dark`). Make wraps each single row in its own card (`make-dark`). Settings groups rows inside one card (`settings-dark`). Automations stacks disclosure cards (`automations-dark-2`). The light page stacks three of them in one column: a pill button, a flat row with a divider, then disclosure cards (`light-page-dark`).
10. **Inconsistent. The workbench is a phone page wrapped around a tool.** It opens "New circuit" as a dialog with a floating-label field and stacked board chips, where every other prompt is a sheet (`~/scratch/workbench-shots/d01-dark-new.png`). It shows engine ids to the user: "LED led1", "Push button btn1", "Hold to press btn1" (`d03`, `d06`, `d15`). Three bars stack at the bottom (part or tool bar, run bar, navigation bar), the lesson link truncates ("Lesson: A button turns t…"), and the board sits under a band of empty canvas (`workbench-canvas-dark`). Make calls it "Workbench" and the page it opens is titled "Simulator" (`make-dark`, `workbench-dark`). The program sheet gives every lesson the same icon and says "Writing your own code here comes later" (`d13-dark-program-sheet.png`).
11. **Inconsistent. Selected looks three different ways.** A selected filter chip fills with the full accent ("Every day" and "PM" in `trigger-time-form-dark`, "Installed" in `tv-apps-dark`, "Tools" in `d18-dark-tools-serial.png`). A selected segment uses the soft accent (`automations-dark`). A selected sheet row uses the soft accent with a check (`mode-sheet-dark`). The full accent then means both "the main action" and "this is picked", so the primary button stops standing out. The chip fill comes from `chipTheme.selectedColor: p.accent` in `theme.dart` and from `OmniFilterChip`.
12. **Inconsistent. Edges that tell you something is a field or a button are too faint.** The line colour that outlines fields, ghost buttons and the segmented track measures 1.46:1 on the dark background and 1.51:1 on the light one, against the 3:1 a control boundary needs ("Find a device" in `devices-dark`, "Add a step" in `editor-dark`, "Try again" in `light-page-light`). Muted text on the `highest` surface is 4.41:1, just under 4.5:1.
13. **Inconsistent. Wide screens stretch instead of laying out.** At tablet width Settings rows run about 800 dp from icon to chevron, Home's room row is half empty, and the Devices detail pane is as narrow as the list (`tablet-settings-dark`, `tablet-home-dark`, `tablet-devices-light-page-dark`). The desktop build stretches discovery rows across the window under a centred empty state (`desktop-home-empty-dark`). No template sets a content width, page margins stay 16 dp at every width, and three screens carry their own width breakpoints (`learn/lesson_page.dart` 640, `fun/your_home_page.dart` 520 and 340, `home/run_section.dart`).
14. **Inconsistent. Forms have no shared field.** The add form puts a filled Name field 8 dp above a Room dropdown whose label sits on its border, then shows two primary-coloured buttons on one page (`add-bulb-form-dark`). Search is three shapes: an accent-outlined field with a chevron (`search-dark`), a quiet filled field (`devices-dark`) and a filled field with a magnifier (`trigger-picker-dark`). Security shows three disabled buttons of three styles at once and no hint of what to do first above them (`settings-security-dark`). There are 89 raw `TextField`s with 92 hand-written `InputDecoration`s and no field component.
15. **Polish. Labels, titles, tiles and chip rows.** Labels start lowercase or show raw values: "no card yet: write one or scan it" (`tag-dark`), "running" (`tv-apps-dark`), "built in" and "saves a file in Download/OmniDen" (`settings-alerts-dark`, `settings-backup-dark`); 73 such literals in 14 files, apart from the trigger picker's deliberate sentence continuations ("At a time" / "every day, on weekdays..."). The lesson and sample pages repeat the page title as the hero title (`lesson-dark`, `sample-detail-dark`). Tiles in one row differ in height and the room tiles miss the grid (`home-dark-4`, `automations-dark`). Chip rows cut a chip mid-word at the margin ("Calls," in `trigger-picker-dark`), leave orphans ("Sun" in `trigger-time-form-dark`, the lesson's jump chips in `lesson-dark`), and a four-way segmented control wraps its labels (`sample-detail-dark`). The rule editor's When block keeps a tall empty band, and its connector to Then is a short stub at the left edge (`editor-dark`).

### Device pages by kind

Every built-in driver, grouped by the page it opens from the Devices list on disk today (`devices/open_device.dart`, `devices/device_text.dart` `kindOf`).

| Kind | Page it opens | What is left over | Page it should open |
| --- | --- | --- | --- |
| Lights (four drivers) | Generic device page with the light controls | Fine in front. The hero's subtitle is empty when the light has no room | Device detail with `OmniHeroCard` state and `OmniSliderRow`s |
| LED strip | Generic device page | Its own page is built and unreachable | The LED strip page |
| Plugs and switches (six drivers) | Generic device page | Hero says only "On" or "Off". Energy readings are dense `ListTile`s | Device detail with an energy reading in the hero |
| TV over the network debugger, or paired with the on-screen code | TV page | Dense front (issue 8) | TV detail with the six-key front |
| Two other TV makes, the media centre | Generic device page | Hero "On" only, lowercase raw key buttons, raw text field | TV detail on `OmniRemoteKey` and `OmniDPad`, the same remote as the TV page |
| A streaming stick, a media renderer, a cast speaker | Generic device page | Hero "On" only, action rows | Speaker or TV detail by what it can do |
| Speaker with groups | Generic device page | The speaker page is built and unreachable | The speaker page |
| Media servers (two drivers) | Generic device page | The library page is built and unreachable | The library page |
| IR remote | IR remote page right after adding, the generic page after that | Two pages for one device | The IR remote page, always |
| This phone | Generic device page, phone branch | The torch and Do Not Disturb switches say "It does not report whether it is on" beside a switch that shows off | Device detail with action rows, not switches, for states it cannot read |
| Another phone over the network debugger | TV page in phone mode | Fine | Same |
| Boards (two drivers) | Board page | `OmniProblem` needed (issue 4) | Same |
| Sensors (three drivers) | Sensor page when every capability is a reading or an event | A sensor with one switch falls back to the generic page | Sensor detail |
| NFC tag | Tag page | Lowercase hero caption | Same |
| Weather | Generic device page, then a row to the weather page | Two pages for one device | The weather page |
| Computers over SSH, a radio hub device, a home-automation entity | Generic device page | Hero "On" only where they report power, "Run" rows that ask before each command | Device detail with action rows |
| Person, place | Not listed on Devices | | |

Plugs, sensors, speakers, LED strips and media servers were not on the emulator, so their rows come from the routing code and the capability renderer, not from a screenshot.

### What the source shows

Counts over every `.dart` file in `lib/ui/` except `lib/ui/design/` and `theme.dart`, with line comments removed. "Chrome" also leaves out the drawing code of the simulator, the workbench, the plotter and the diagram painter, whose colours are the parts they draw.

| Measure | All screens | Chrome only |
| --- | --- | --- |
| `EdgeInsets` with a raw non-zero number | 16 | 15 |
| `SizedBox` with a raw width or height | 19 | 18 |
| `BorderRadius` or `Radius` with a raw number | 29 | 7 |
| `fontSize:` with a raw number | 13 | 1 |
| `Color(0x...)` literals | 157 | 43 |
| `Colors.*` other than `transparent` | 13 | 6 |
| Raw `TextStyle(` | 12 | 12 |
| `Container(` | 69 | 55 |
| `Padding(` | 200 | 182 |
| Private widgets named like a component (`_Header`, `_Row`, `_Section`, `_TemplateCard`, ...) | 47 | 43 |
| Raw icon `size:` numbers | 67 uses, 19 different values from 5 to 96 | |
| Raw width or height numbers on any widget | 114 | |

The raw-number counts are small. The spacing that pages choose with tokens is the larger problem:

- Vertical gaps between widgets are written by hand 355 times. 140 pick `OmniSpace.sm` (8) and 139 pick `OmniSpace.md` (12) for the same kinds of step, 39 pick `xs`, 17 pick `lg`.
- `EdgeInsets` take 68 different shapes across 259 uses, the most common being `only(bottom: sm)` (36), `only(top: sm)` (30) and `only(bottom: md)` (27).
- The design layer itself has off-grid insets: `OmniSectionHeader` and `OmniListRow` pad 2 dp at the start, so headings and row text sit 2 dp in from paragraphs and fields.

Per folder, outside `design/`:

| Folder | Raw insets | Raw boxes | Raw radii | Raw font sizes | `Color(0x)` | `Colors.*` | `TextStyle(` | `Padding(` | Look-alikes |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| automations | 8 | 4 | 2 | 0 | 2 | 0 | 3 | 62 | 13 |
| simulator | 0 | 0 | 20 | 12 | 90 | 7 | 0 | 8 | 1 |
| tv | 1 | 1 | 1 | 1 | 24 | 6 | 1 | 18 | 3 |
| tools | 2 | 2 | 0 | 0 | 12 | 0 | 3 | 8 | 6 |
| workbench | 1 | 1 | 2 | 0 | 12 | 0 | 0 | 10 | 3 |
| devices | 1 | 5 | 1 | 0 | 11 | 0 | 0 | 13 | 4 |
| learn | 0 | 2 | 0 | 0 | 0 | 0 | 5 | 13 | 7 |
| settings | 1 | 1 | 0 | 0 | 0 | 0 | 0 | 19 | 2 |
| home | 2 | 1 | 0 | 0 | 1 | 0 | 0 | 18 | 1 |
| add, boards, fun, help, ir, lights, make, media, onboarding, shell, tags, the LED strip folder | 0 to 1 each | 0 to 1 each | 0 to 2 each | 0 | 0 to 3 each | 0 | 0 | 0 to 11 each | 0 to 2 each |

Worst files for raw spacing, radius, type and colour: `simulator/part_art.dart` (53 colours, 9 radii), `simulator/sim_colors.dart` (33 colours, already a palette file), `tv/tv_widgets.dart` (20 app badge colours), `simulator/breadboard_painter.dart`, `tools/plotter.dart` (12 colours), `workbench/workbench_page.dart` (10 colours), `devices/light_panels.dart` (11 preset colours), `learn/code_view.dart` (4 `TextStyle`s), `tools/terminal_screen.dart` (3 `TextStyle`s), `automations/sentence_row.dart`.

Components the screens rebuild because the design layer lacks them: a text field and form row (89 fields), a switch row (59 raw `Switch`es placed by hand in rows), a scrolling chip row (40 `Wrap`s), a grouped list card, a remote key and D-pad (two private `_DPad`s), and a full-screen tool page (`workbench/workbench_page.dart` and `automations/diagram/run_view.dart` still build on `OmniPage`, the workbench opens three raw `OmniSheet`s and two `AlertDialog`s).

## Requirements

1. The same job looks the same and sits at the same distance from its neighbours on every screen.
2. A screen never writes a number for spacing, size, radius, colour or text. It names a role, and a change to the role reaches every screen.
3. Every control is at least 48 dp, text meets 4.5:1 on its surface, and control boundaries meet 3:1, in both themes.
4. Layouts hold at 200 % text with no text cut off in front.
5. Tablets and desktops get a readable width and proper margins, not a stretched phone.
6. A test fails when a screen goes off the system, and every component can be seen in one place in both themes.

## UX principles

These rules decide what a screen shows and where a control goes, before any token or component is picked. Each comes from published platform guidance and usability research, restated for a home app.

1. **The common job is in front, and the rest is one step behind it.** A light's page shows power, brightness and colour. Moving scenes, music sync, the room and the address sit under More settings, and nothing is ever more than two levels down.
2. **Every choice starts at a good default.** Most people never change a default, so the default is what most homes would pick, low risk, light on battery and quiet. A template automation opens filled in, a new circuit opens on the Uno, and a light offers white and colour presets.
3. **Ask only what the app cannot find out for itself.** Home location offers this phone's location before a city search, Add looks on the Wi-Fi before offering Add by hand, and the theme and text size come from the phone.
4. **A screen has one primary action.** It takes the full accent and everything else is ghost or text. The add form has one Add, and Security shows one next step at a time.
5. **What the thumb does most sits where the thumb reaches.** The top of a tall phone is for reading, the middle band holds the controls used most (tiles, sliders, the D-pad), and the bottom holds commit and create (the action bar, the floating button). The header keeps only occasional actions such as search, help, Add and More.
6. **An option lives where it takes effect.** A choice that changes one screen or one thing is on that screen or that thing's page. Settings holds only house-wide choices set about once: theme, alerts, modes, backup, places, permissions and connections.
7. **A specific choice overrides the general one and shows what it inherits.** The order is house, then room, then device. A device's row reads "Same as the house, after 10 minutes" until someone changes it, and Reset brings the house value back.
8. **Act at once and offer Undo, and ask first only when it cannot be undone.** Removing an automation, a scene, a room, a pin or a place happens on tap, with Undo in the message and the item kept in Recently removed. A confirmation stays for losing data for good (a device and its history, a house), flashing a board, restoring a backup and running a command on another computer.
9. **Show things so nobody has to remember them.** Favourites, recently used items, suggestions, and the state of every thing in words. Search shows recent searches and recently opened things before anything is typed.
10. **Everything can be found by search, settings included.** One search finds devices, automations, scenes, actions and every settings page by its name and the words people use for it. Each tab's header search starts in that tab.
11. **Interrupt only for what needs the person now.** Home shows one notice at a time, the most important first, and a notice that does not block use can be put away with Not now. Dialogs are for a yes or no that cannot wait, status sits beside the thing it describes, and success is announced only when it is not visible.
12. **An empty screen teaches the next step.** It says what will be here and why it is empty, and offers the one action that fills it, with a sample to try where one exists (a sample circuit, a template automation).
13. **Words say what happened and what to do, in the person's terms.** Sentence case, a verb on every button, the cause and the fix in every error, no engine ids or raw addresses in front, and state never shown by colour alone.
14. **Every hidden path has a visible one.** A long press, a swipe or a drag is a shortcut for something the page or its More menu also offers, and a screen reader gets it as an action.

## Simple by default, every choice kept

Every choice the app offers keeps a place in one of three layers. Simplifying a screen moves a choice to a deeper layer. It never removes the choice.

1. **In front.** What the page shows when it opens.
2. **One tap away.** A disclosure, a More buttons section, a sheet, a segment or the hold menu on the same page.
3. **Advanced.** The thing's own More settings disclosure for choices about that thing, or a Settings page for choices about the whole house.

### What each area shows

| Area | In front | One tap away | Advanced |
| --- | --- | --- | --- |
| Home | The greeting with the house and mode, at most one notice, Favourites as tiles, Scenes as run buttons, Rooms | A tile's quick controls (hold), a room with one brightness for all its lights, Needs you, the mode sheet, search | Favourites edit and order, houses (Settings) |
| Devices | Every device by room, its state in words | By type, Needs a look, search, Add | Rooms (Settings) |
| Light | Hero with power and level, brightness, warmth or colour with presets | Automations, Activity | More settings: room, name, follow the sun, moving scenes, music sync, address |
| Plug and switch | Hero with power and the energy reading | Energy history, Automations, Activity | More settings: room, name, alerts for this device |
| TV and media centre | D-pad with OK, Back, Home, Menu, Play or pause, Volume down, Mute, Volume up, power in the header | More buttons (channels, input, numbers, voice, colours, guide), typing, Apps, Screen | TV tools, pairing and network debugging, More settings |
| Speaker and media server | What is playing, play or pause, volume | Group, library, cast | More settings |
| IR remote | The keys for its kind: a TV's keys, or an air conditioner's temperature, mode and fan | Numbers, learned buttons, swing | Learn a new button, its code set, More settings |
| Board | Hero with its state, its parts with live values | Add a pin, a part's sheet, firmware | Wi-Fi over USB, address, remove |
| Sensor and weather | The current readings | History chart, the next hour and the day | More settings |
| NFC tag | What a scan does | Activity, write the card | Use a different card, rename, remove |
| This phone | Torch and Do Not Disturb as action rows, battery | Its run actions | Phone setup (Settings) |
| Automations | Cards with their on switch, scenes with run buttons, All, Rules and Scenes | New, search, Recently removed | Waiting, insights, share and import |
| Rule editor | When, Only if and Then as sentences, tap a word to change it, Save | Options (ask first, notify, colour, icon), Test run, the step library, Activity | The flow diagram |
| Add and setup | Found nearby, import from a light app, Add by hand by kind | The guided steps for a kind, pairing | Type an address, a cloud account, a host key |
| Make | Your boards, the next lesson with Continue, the workbench, the serial terminal | All lessons, samples, tools | Network tools, calculators |
| Learn and a lesson | The next lesson and Continue; in a lesson, the goal and what you need | Jump to a step, the simulator, the code | Edit the code |
| Workbench | The canvas, the part bar, run | The part library with search, the program sheet, the serial and plotter tools | Part properties, the wiring list for screen readers |
| Settings | Your home, This phone, Running it, Connections, each with its state | Each page | For developers, closed by default |

### Defaults and presets

- **Home.** The first four devices added are starred as favourites, so Home is useful before anyone opens Edit. Scenes run with one tap, and the mode follows the house.
- **Devices.** The list opens by room. Needs a look counts only devices that are meant to answer.
- **Lights.** White presets from warm to daylight and a set of colour presets. A room offers one brightness for all its lights.
- **TV and remotes.** The six keys every remote session uses, with the full remote one tap down. Long press repeats volume and arrows.
- **Automations.** Templates, ideas and a device page's "Make an automation with it" open the editor with the rule filled in. A typed request becomes a rule to check in the editor. Ask first and notify wait under Options.
- **Add and setup.** Discovery starts on its own. A found device takes the name it reports and the room last used, both changeable in the same sheet.
- **Set up your home.** Five steps (you, home, presence, a device, an automation), each with the answer the app already found as its content, Skip on every step, and Settings picks up where it stopped.
- **Make and Learn.** The next lesson is always one tap. A sample program opens on a board on Your boards when the sample supports it and the simulator runs it, otherwise on the first board the simulator runs (the Uno), so its simulator works at once. The other boards stay one tap away in the board chips.
- **Workbench.** A new circuit opens straight away as "Circuit 1", or the next free number, on the board used last. Rename and the board are in the bench's More menu.
- **Settings.** The phone's own light or dark theme, automatic backup on, and each permission asked when the feature that needs it is first used.

### Where customisation lives

Each kind of choice has one home, so people learn where to look once.

- **In place, on the screen it changes.** View choices (By room, By type, Remote, Apps, Screen), filters, sort, the favourite star, the favourites order, a device's level and colour. Rule: a choice that changes only what this screen shows, or the one thing it shows, is on this screen.
- **On long press, as a shortcut.** Quick controls, favourite, room, rename and remove for any device tile or row, and the same set for automations and scenes. Rule: a long press only repeats what the page or its More menu already offers, and every tile and row of a kind answers it the same way.
- **In the thing's More settings.** Room, name, address, follow the sun, alerts for this device, firmware. Rule: a choice about one thing, changed rarely, sits at the bottom of that thing's page and shows the house value it overrides.
- **In Settings, for the whole house.** Theme, alert defaults, modes, places and people, home location, security, backup, phone setup, connections, developer tools. Rule: a choice goes in Settings only when it applies across screens and is set about once.

Overrides run house, then room, then device. The house sets a default in Settings, a room can set its own where a room-wide value makes sense (one brightness for its lights), and a device's More settings can set its own. Each level shows the value it inherits and offers Reset.

### Where actions sit on a tall phone

The screen has three bands, and each kind of action has one.

1. **Top, for reading.** The page title, the hero's state and the header icons. Only occasional actions live here: search, help, Add, a favourite star and More.
2. **Middle, for the controls used most.** Home's tiles, a light's sliders, the D-pad and its keys, a lesson's steps. People read and tap most accurately in the middle of the screen and scroll what they want into it.
3. **Bottom, for commit and create.** The action bar of a form, an editor, a flow or a sheet, the floating New button, the navigation bar and a tool's bar. Destructive actions never sit next to the primary one.

On a wide window the bands hold inside each pane, so an editor's action bar stays at the bottom of its pane.

### Home as a dashboard of devices

1. Favourites first: the person's own tiles, starred anywhere, reordered on Home with Edit.
2. A tile does three things: tap its icon to switch it, tap the tile to open it, hold it for quick controls such as brightness. Its state reads in words under the name.
3. Scenes come next as run buttons, one tap each.
4. Rooms follow as tiles, each opening that room's devices with one brightness for its lights.
5. One notice at most, and the problem count behind Needs you in the header, so a home with a device that is often off still looks calm.

### What the best home apps get right, taken in

The most used home and automation apps were compared with Omni Den area by area: their dashboards, device controls, setup, automation editors, scenes, modes, history, notifications, homes and members, widgets, search and settings. Each row is the pattern taken in, how it looks in Omni Den, and the component or page shape it uses.

| Area | Pattern taken in | How it looks in Omni Den | Component or page shape |
| --- | --- | --- | --- |
| Home and dashboard | A row of kinds, each with its state, each opening that kind across every room | The chip row under the greeting gains "Lights, 2 on", "Doors, all shut", "21°C" and "1.2 kWh today" beside the mode and security chips. A kind chip opens a list of that kind by room, with All off for lights. A kind with nothing in the house shows no chip | `OmniChipRow` of status `OmniChip`s, List page |
| Home and dashboard | Edit in place | Edit on Home drags tiles and whole sections (Favourites, Scenes, Rooms, Energy, Activity) and offers a wide tile for a TV, a reading or energy. Nothing switches while editing, so rearranging never turns a light on | Dashboard, `OmniTile` device and wide variants, a drag handle per section |
| Home and dashboard | Favourites suggested from use, never moved by themselves | A device opened most days that is not a favourite gets one suggestion card, "Add Living room TV to Favourites?", with Add and Not now | The suggestion card slot, `OmniCard` |
| Device page | One level control that only sets the level | The slider under the hero sets only the level. Power is its own target at the hero's edge, and the presets are one scrolling row | `OmniHeroCard` state, `OmniSliderRow`, `OmniChipRow` |
| Quick control | The icon switches, the rest opens, a hold gives quick controls | Home tiles already work this way. Every device row and every automation and scene card answers the same three ways | `OmniTile`, `OmniListRow`, the quick control sheet |
| Add and onboarding | Finish with the automations people make next | After adding, a last step offers two filled-in automations for that kind, each opening the editor to check and save: a motion sensor offers "Light on when it sees someone, off after 5 minutes", a lamp offers "On at sunset". Skip closes it | `StepFlow` done step, `OmniListGroup` of template rows |
| Add and onboarding | A device found later is mentioned once | A device that appears on the Wi-Fi after setup shows one Home notice, "Found a light called Hallway", with Add and Not now. After Not now it stays listed on Add | `OmniBanner` with a quiet second action, Dashboard |
| Automation editor | Replace a device in every automation at once | Removing a device, and adding a new one of the same kind, offer "Use Hallway lamp in its place in 3 automations", listing the automations it changes. The swap is one engine command, so the CLI does the same | `confirm` with a second action, a picker sheet, List page |
| Scenes | Undo puts things back | Running a scene shows "Movie time ran" with Undo, which returns each device the scene changed to its state just before the run (Decision 9) | The message bar's Undo |
| Modes | A manual pick says how long it lasts | While the mode follows who is home, a mode picked by hand reads "Until someone leaves or comes home" in the mode sheet, which is what the engine already does | `showPickerSheet` row subtitle |
| Activity and history | One logbook, filtered by thing and by day | Beside the kind chips, a filter for one device or room and a day picker. A device's Activity opens the same logbook already filtered to it | List page, `OmniChipRow`, picker sheet |
| Notifications | One updating notification per source, and problems never beside suggestions | Kept as built: one notification per automation and title, updated in place, and a device's "back online" replacing its "not answering". Home keeps the notice, Needs you and the suggestion cards apart, so turning suggestions off never hides a problem | System notification, Dashboard |
| Widgets and outside-the-app controls | State and action in place, unlock before a door | A Favourites widget shows each favourite's state in words and switches it in place. It follows Home's Favourites unless given its own list (Decision 8). The same favourites appear in the system's device controls and quick settings on each platform. A lock or a door asks for the phone's unlock first, and every control shows on, off and sending | Platform widget drawn from the `OmniTile` states. The run widgets, tiles and shortcuts stay for scenes and automations |
| Search | One box for things, automations, settings and commands | Kept as built, with each tab's header search starting in that tab | List page, `OmniSearchField` |
| Settings | Look for every lost device at once | Needs you gains "Look for them all again", which runs a device's Find it on the network for every device that is not answering and says which came back | Overlay with `OmniActionBar` |
| Multiple homes | A house picker at the top | Kept as built: the switcher under the greeting and the switch on arrival. A second person gets the full app on the same home, as the hub design settles | Dashboard header |
| Multiple homes | What each person and agent can do, in plain words | The hub page says under "Phones connected" that each phone can do everything in the app, and each agent access level reads as a short list of what it may and may not do | `OmniListGroup` with a plain list in the subtitle |
| Home and dashboard | Teach the tiles once | The first Home with a device shows one card, "Tap a tile's icon to switch it, tap the tile to open it, hold it for quick controls", with Got it. It takes Home's one notice slot and never comes back once put away | `OmniBanner` info with a dismiss, Dashboard |
| Step library | An example under every kind | Each trigger, condition and action kind carries one example sentence under its name: "At a time" reads "like 7:00 on weekdays", "A device changes" reads "like the hall door opens". A person picks by recognising a sentence, not by decoding a category | `LibraryChoice` row with an example line, Overlay |
| Step library | Every kind listed, and why one cannot be used | A kind the home cannot use yet stays in the library, dimmed, and a tap says why and what to do: "Nobody's phone says where they are yet. Set up Places and people first." (Decision 10) | A disabled row that still answers a tap, the message bar |
| Rule editor | The unmet need on the step it breaks | "Needs the home's location" sits under the sunset step itself, in the warning colour, with Set it. The rest of the editor keeps working and Save keeps the rule | `OmniListRow` inline warning |
| Automations list | Saved with problems, off and marked | A rule saved with a missing piece stays off. Its card reads "Off. Needs the home's location", and turning it on opens the editor at that step | Automation card status line |
| Rule editor | Leaving with edits offers a draft | Back on an edited automation asks once: Keep editing, Save as draft or Discard. A draft is saved off, marked Draft on its card, and never runs until it is saved for real (Decision 12) | `confirm` with three answers |
| Rule editor | How long a state lasts, on any condition | A device condition has "For at least", from 1 minute to a day, so "the door has been open for 10 minutes" needs no trigger of its own | The condition form, `OmniChipRow` |
| Rule editor | Try the steps as soon as there are any | Test run is in the action bar once Then has a step, before the rule has a When | `OmniActionBar` second action |
| Rule editor | Choices summed up in plain words | Kept as built: Monday to Friday reads "on weekdays", Saturday and Sunday "on weekends", all seven "every day", in the editor, on the cards and in the CLI (`daysWords` in the engine) | Engine words |
| Pickers | A single choice commits on the tap | A sheet that picks one thing closes on the row tap with no Done (Decision 13). A sheet that picks several keeps its action bar | `showPickerSheet` |
| Rooms | A room in one tap | Add a room and the room field in Add offer the usual names as chips over the name field: Living room, Kitchen, Bedroom, Bathroom, Hall, Office, Garage and Garden. A chip fills the field, which can still be changed | `OmniChipRow` over `OmniTextField` |
| Add and onboarding | The reset step drawn, the need said first | Each kind's guided steps open with a drawing of the step that readies it (switch it off and on three times, hold the button for 5 seconds) and say before the first step what it needs, such as a bridge or a cloud sign-in | `StepFlow` step with a drawing |
| Notifications | Say when the phone blocks them | While the phone blocks Omni Den's notifications, Alerts and modes opens with "This phone blocks notifications from Omni Den, so no alert reaches you" and Turn on, which opens the phone's own setting | `OmniBanner` setup |
| Outside the app | Create from the launcher | A long press on the app's icon offers Add a device, New automation and New scene, beside the run shortcuts a person picked | Launcher shortcuts |
| Accessibility | Labels that read well | No label says "null" or has an empty slot, no label carries a role word such as "Button", two cards never share one generic label, and every drag handle names its job ("Move Desk lamp up"). Every pushed page has a back arrow, and system Back always leaves | The label and back test |

Left out, each for a reason:

- **A floor-plan view of the home.** Users of the apps that have one report odd scaling, caps on floors and rooms, edits that fail to save and a large download. Room tiles already say what is on where.
- **Moving wallpapers and decorative characters.** They lower contrast, and users report buttons that are hard to see on them.
- **Problems shown as dismissible cards among suggestions.** Where this shipped, putting suggestions away also hid devices that had stopped answering.
- **A drag slider on every Home tile.** On a scrolling grid a drag changes a light by accident. Brightness stays one hold away, and a room tile keeps its one brightness on hold.
- **Scenes as automations with no trigger.** A scene captured from how things are now, run in one tap, is clearer than a rule with nothing in When.
- **A second editor for harder automations.** One sentence editor with the flow diagram as its deeper layer keeps every choice in one place.
- **Features behind a subscription or a cloud account.** Everything runs on the phone or the hub, and every feature is in the app.
- **Settings behind a profile picture.** Settings stays a tab with its own search.
- **Widgets that only open the app, and caps on how many things a widget holds.**
- **Every permission asked as the app starts.** Asked together, with no feature in sight, the reasons do not land and a denial is hard to undo. Each permission is still asked when its feature first needs it.
- **Two questions in a row for one save.** A rule saved with a missing piece says so once, on its own card.
- **An empty card for every day in the logbook.** One empty state says nothing happened in the days shown.
- **Checking a field only with a passing message.** A missing name is marked on the field itself and stays until it is fixed.

Kept as Omni Den has them, because they already do better than the apps compared:

- **Local first.** The engine runs on the phone or the hub with no cloud, so control works through an internet outage, and state comes from an engine that kept running, so nothing reads "Not answering" for a few seconds each time the app opens.
- **A run that changes nothing.** Pretend this just happened and Test run show what each step would do without doing it. None of the apps compared has one.
- **Explained checks.** Why a run was skipped, which triggers fired without a run and which automations clash, on the automation's page. Automations that misbehave with nothing in the log is the most common complaint about every app compared.
- **Earlier versions with Restore, and Recently removed with Undo.**
- **One sentence editor** with Any of these, All of these, Not, keep and while steps, a typed request and templates.
- **The same commands for the app, the CLI and agents,** with an agent's automations waiting for approval.
- **Houses that switch on arrival, scenes saved from how things are now, and one instant search box** for things, settings and commands.
- **The workbench, the simulator and the lessons,** which no home app offers.

### Gaps against today's app

Ranked by how much each one costs a person using the app, worst first. Read from the screenshots in the appendix and from source under `lib/ui/`.

| Rank | Screen | Problem | Fix | Uses |
| --- | --- | --- | --- | --- |
| 1 | Home, Devices, Alerts and modes | A lamp on a wall switch shows "Not answering" on its Home tile, in Needs a look on Devices and in the bell's count (`home_screen.dart` adds "is not answering" to Needs you), and the only control is the house-wide alert switch. A home with two such lamps shows a red 4 every day (`home-dark-top`) | "Tell me when it stops answering" in each device's More settings, reading "Same as the house" until changed. A device set to quiet keeps its "Not answering" state but leaves the counts | `OmniSwitchRow` in the detail page's More settings, the Dashboard's problem row |
| 2 | Outside the app | The Android widgets, Quick Settings tiles and launcher shortcuts run only scenes and automations (the `RunWidget`, `RunTile` and `RunTargets` classes in the Android app). No device shows its state or switches outside the app, and iOS and macOS have no widget or system control at all | A Favourites widget with each device's state in words that switches it in place, the same favourites in the system's device controls and quick settings, and on iOS and macOS a widget and a system control per favourite. A lock or a door asks for unlock first, and every control shows on, off and sending. What they show is Decision 8 | Platform widgets drawn from the `OmniTile` states. The run widgets, tiles and shortcuts stay |
| 3 | Set up your home | "Where is home?" shows a heading over an empty body and a wrapped primary, so the step asks without showing what it will set (`onboarding-setup-dark`) | Each step shows the answer the app found as its body (the place this phone is in, the Wi-Fi it is on, the devices it found), and the primary accepts it | `StepFlow` with `OmniHeroCard` centred, `OmniActionBar` |
| 4 | Home | The presence notice has no way to be put away (`home_notices.dart`), so a home that does not want presence carries a three-line banner on Home for good (`home-dark-top`) | Not now on any notice that does not block use, as suggestion cards already have. The state stays in Settings, where Places and people already reads "Presence not set up" | `OmniBanner` with a second, quiet action, Dashboard |
| 5 | Removing or replacing a device | Removing a device says its automations and links "stop working until it is added again" (`devices/device_sections.dart` `removeDevice`), and a new bulb in the same lamp starts with none of them | "Use another device in its place" when removing, and "Use it in place of Desk lamp in 3 automations" on a new device of the same kind, listing what changes. One engine command does the swap, so the CLI has it too | `confirm` with a second action, picker sheet, List page |
| 6 | Removing an automation, scene, room, pin, map area or saved value | 48 `confirm` calls outside the design layer. Removing a link from its page says "This cannot be undone" (`automation_page.dart`), while the Automations list removes the same kind of automation with Undo (`automations_screen.dart`). Removing a scene asks first and then says it can be put back from Recently removed (`scenes.dart`) | Act on tap and show the message with Undo, keeping the item in Recently removed (rooms, pins, map areas and saved values wait on Decision 7). Keep `confirm` for removing a device (its history goes), a house, firmware, restore, a command on another computer and TV system actions | The message bar's Undo action, `confirm` destructive, the Recently removed list page |
| 7 | Home | The status chips show the house mode, security and presence only (`home/home_screen.dart` `_StatusChips`). How many lights are on, whether a door is open, the temperature and today's energy need the Devices tab or a scroll | Kind chips in the same row ("Lights, 2 on", "Doors, all shut", "21°C", "1.2 kWh today"), each opening that kind by room, lights with All off. A kind the house does not have shows no chip | `OmniChipRow` of status `OmniChip`s, List page |
| 8 | Settings | The tab whose pages are hardest to find has no search. Search already finds every settings page by its title and keywords (`SettingsPlace` in `settings_screen.dart`), but only Home's header opens it | A header search on Settings that filters the tab in place with the same index | `OmniSearchField`, List page header |
| 9 | Devices and Automations | A hold opens quick controls on Home tiles, room tiles and run buttons, but Devices rows and Automations cards do nothing on hold, so the shortcut works in one list and not the next | The same hold menu on every device row and tile, and one for every automation and scene card, each item also in the page's More menu | `OmniListRow` and `OmniTile` hold menu |
| 10 | Scenes | A scene run cannot be taken back, so running Movie time by mistake leaves every light it changed (`automations/scenes.dart`, `home/run_section.dart`) | "Movie time ran" with Undo, which returns each device the scene changed to its state just before the run (Decision 9) | The message bar's Undo |
| 11 | Home, Favourites | Favourites start empty, and the Favourites sheet only stars and unstars (`showFavourites`), so the order cannot be changed | Star the first four devices added. Edit gains drag to reorder | Dashboard tiles, `OmniListRow` with a drag handle in the sheet |
| 12 | Home | The sections keep one order and every tile one size, so a home that uses rooms more than Favourites, or wants the TV wide, cannot say so (`home-dark-4`) | Edit on Home drags whole sections (Favourites, Scenes, Rooms, Energy, Activity) and offers a wide tile. Nothing switches while editing | Dashboard, `OmniTile` wide variant, a drag handle per section |
| 13 | Search | Before typing it shows one lowercase suggestion and nothing recent (`search-dark`) | Recent searches with Clear, recently opened devices and scenes, then suggestions in sentence case | List page with `OmniListGroup` and `OmniChipRow` |
| 14 | Add | Adding ends on the message "Added" and the device's name (`add/guided_steps_page.dart` `followAdded`), so the automations people make next for that kind are found later, from the device's page | A last step with two filled-in automations for the kind (a motion sensor's light on when it sees someone, a lamp on at sunset), each opening the editor to check and save, and Skip | `StepFlow` done step, `OmniListGroup` of template rows |
| 15 | Home, Add | Discovery shows what it found on Add and on an empty Home (`home/empty_home.dart`). A device that joins the Wi-Fi later is seen only by opening Add | One Home notice per new device, "Found a light called Hallway", with Add and Not now, inside the one-notice rule. After Not now it stays listed on Add | `OmniBanner` with a quiet second action, Dashboard |
| 16 | Security | An "Off" hero, a banner saying to choose sensors first, then three disabled buttons of three styles (`settings-security-dark`) | Until sensors exist, the page is a teaching empty state with Choose sensors as its one button. Arm away and Arm at home appear once there is something to watch | `OmniEmptyState` in the instant form page, then `OmniActionBar` |
| 17 | Logbook | Filters are by kind only (All, Devices, Automations, People, Modes and security), with Earlier for older days (`home/logbook_page.dart`), so finding what one device did on one day means scrolling | A filter for one device or room and a day picker beside the kind chips. A device's Activity opens the same logbook already filtered to it | `OmniChipRow`, picker sheet, List page |
| 18 | Needs you | Each device that is not answering has its own Find it on the network (`devices/device_sections.dart` `offlineProblem`). When several devices change address at once, each needs it, one page at a time | "Look for them all again" on Needs you, running the same find for each device that is not answering and saying which came back | Overlay with `OmniActionBar` |
| 19 | Sample program | The board starts on the first board the sample lists (`samples_page.dart`), which shows "Simulator for this board is coming" when that board cannot be simulated, and ignores the board on Your boards (`sheet-light-details`) | Start on the user's board when the sample supports it, then the first board the simulator runs | `OmniChipRow` of boards, Detail page |
| 20 | Light and plug pages | Power, the control used most, sits at the top right of the hero, about a fifth of the way down a 915 dp screen, while the lower half holds closed disclosures (`light-page-dark`) | The brightness slider directly under the hero, and the hero's power target kept at the hero's lower edge, so both sit in the middle band | `OmniHeroCard` state, `OmniSliderRow` |
| 21 | Workbench | A new circuit asks for a name and a board before the bench opens (`workbench_list_page.dart`) | Open the bench straight away with the next free name on the board used last. Rename from the header | Full-screen tool, `PromptSheet` for rename |
| 22 | House mode sheet | While the mode follows who is home, a mode picked by hand lasts until the next arrival or leaving (the engine's `HouseModes`), and the sheet does not say so (`home/mode_picker.dart`) | "Until someone leaves or comes home" under the picked mode while the mode follows who is home | `showPickerSheet` row subtitle |
| 23 | Home, Favourites | A device opened most days that is not a favourite stays a scroll away, and nothing suggests starring it | One suggestion card, "Add Living room TV to Favourites?", with Add and Not now. Nothing is starred or moved without a tap | The suggestion card slot, `OmniCard` |
| 24 | Rule editor and Automations | Save stays off until every step is complete (`rule_editor.dart` passes `missing` to the action bar), so a rule missing one piece, such as the home's location for a sunset trigger, cannot be kept. The reason sits above the bar, away from the step it is about | The missing piece under the step it breaks, with an action to fix it. Save keeps the rule off, and its card reads "Off. Needs ..." | `OmniListRow` inline warning, the automation card's status line |
| 25 | Rule editor | Back on an edited automation offers Discard or Keep editing only (`EditorPage`), so a half-built rule is lost or keeps the person on the page | Keep editing, Save as draft or Discard. A draft is saved off and marked Draft on its card (Decision 12) | `confirm` with three answers |
| 26 | Step library | A kind the home cannot use is left out (`condition_pickers.dart` adds the presence kinds only when there are people, and device kinds only for devices that report a state), so a person never learns it exists | Every kind listed. One the home cannot use is dimmed, and a tap says why and what to do (Decision 10) | A disabled row that answers a tap, the message bar |
| 27 | Step library | Rows give a kind's name and at most a short hint ("Between two times", "across midnight when the first is later") | An example sentence under every trigger, condition and action kind | `LibraryChoice` example line |
| 28 | Rule editor | Test run waits for a complete rule (`onSecondary: ready ? _test : null`), so the steps cannot be tried while the When is still empty | Test run as soon as Then has a step | `OmniActionBar` second action |
| 29 | Conditions | A device condition checks the moment only. "Open for 10 minutes" needs a keep step built by hand | "For at least" on every device condition, compiled by the engine into the same check held for that long | The condition form, `OmniChipRow` |
| 30 | Alerts and modes | When the phone blocks Omni Den's notifications, the alert switches still read on and nothing says no alert will arrive (`settings/alerts_page.dart`) | A setup banner at the top with Turn on, shown only while the phone blocks them | `OmniBanner` setup |
| 31 | Rooms | A room name is typed every time, in Rooms' Add a room and in Add's room field (`settings/rooms_page.dart`, `add/room_field.dart`) | The usual room names as chips over the field | `OmniChipRow` over the field |
| 32 | Home | Nothing on the first Home says that a tile's icon switches it, the tile opens it and a hold gives quick controls | One dismissible card on the first Home with a device, inside the one-notice rule | `OmniBanner` info with a dismiss |
| 33 | Outside the app | The launcher shortcuts hold only the scenes and automations a person picked (`RunShortcuts` in the Android app). Nothing on the icon creates | Add a device, New automation and New scene as launcher shortcuts | Static launcher shortcuts, `ShellLink` |
| 34 | Add | Getting a device ready is said in words only (`add/guided_steps_page.dart`), and a need such as a bridge shows only on the step that needs it | A drawing of the reset step, and what the kind needs said before its first step | `StepFlow` step with a drawing |
| 35 | Hub and agents | The hub's phones connected list says nothing about what each phone can do, and an agent's access level names the level without listing what it covers | A plain list of what each role can do, under the phones and under each access level | `OmniListGroup` subtitles |
| 36 | Every screen | No test catches a screen reader label that says "null", carries a role word ("Run Button"), repeats one generic label on every card, or leaves a drag handle unlabelled | The label rules in the enforcement tests | The label and back test |
| 37 | Every pushed page | No test checks that a pushed page has a back arrow, so a page that drops it is found only by a person stuck on it | The back-arrow rule in the enforcement tests | The label and back test |

## Token set

Tokens come in two layers. The scale layer is the raw steps (`OmniSpace`, `OmniShape`, the type sizes). The role layer names what a value is for (`OmniGap.section`, `OmniInset.card`, `OmniText.body`). Screens read only the role layer. Components may read either. Changing a role changes every screen that uses it, and changing a scale step changes every role built on it.

```mermaid
flowchart LR
  scale["Scale: 4 dp steps, corner steps, type sizes, colour values"]
  roles["Roles: gaps, insets, text roles, surface and content colours"]
  comps["Components: row, card, field, banner, sheet..."]
  pages["Page shapes: list, detail, form or flow, dashboard, tool"]
  screens["Screens fill slots"]
  scale --> roles --> comps --> pages --> screens
  roles --> pages
```

### Spacing scale

A 4 dp grid with 8 dp as the main step. Names stay as they are so no call site breaks.

| Token | Value | Status |
| --- | --- | --- |
| `OmniSpace.none` | 0 | new |
| `OmniSpace.xs` | 4 | unchanged |
| `OmniSpace.sm` | 8 | unchanged |
| `OmniSpace.md` | 12 | unchanged |
| `OmniSpace.lg` | 16 | unchanged |
| `OmniSpace.xl` | 24 | unchanged |
| `OmniSpace.xxl` | 32 | changed from 40, 3 uses |
| `OmniSpace.xxxl` | 48 | new |
| `OmniSpace.screen` | 16 | retired into `OmniInset.page` |

### Gap and inset roles

These replace the hand-placed `SizedBox` and `EdgeInsets` in screens. Components carry no outside margin. The template or `OmniSection` places the gap between two blocks, so a card followed by a header always gets the same space.

| Role | Value | Where it goes |
| --- | --- | --- |
| `OmniGap.text` | 4 | Title to subtitle, field to helper text, label to value |
| `OmniGap.inline` | 8 | Icon to label inside a button or chip, chip to chip, button to button in a bar |
| `OmniGap.item` | 12 | Card to card and tile to tile in a stack or grid on a phone |
| `OmniGap.field` | 16 | Field to field in a form, control row to control row in a card |
| `OmniGap.header` | 8 | Section header to its first item |
| `OmniGap.section` | 32 | End of one section to the next section header, and hero to the first section |
| `OmniGap.pageTop` | 8 | Page title (or pinned filters) to the first block |
| `OmniInset.page` | 16, 24, 32 | Left and right page margin by width class (below) |
| `OmniInset.card` | 16 | Inside a card, hero, banner, disclosure body and sheet body |
| `OmniInset.row` | 16 by 8 | Inside a row in a grouped card. A row in a plain collection has no side inset, so its text lines up with the page margin |
| `OmniInset.chip` | 12 by 8 | Inside a chip and a segment |
| `OmniInset.button` | 24 by 16 | Inside a button |

Today the same steps use 2, 8, 12 and 16 depending on the component: `OmniCard` 16 by 12, `OmniHeroCard` 16, the disclosure header 12 by 8, `OmniTile` 12, `OmniListRow` 2 by 8 and `OmniSectionHeader` 2.

### Layout tokens

| Role | Compact, under 600 | Medium, 600 to 839 | Expanded, 840 to 1199 | Large, 1200 and up |
| --- | --- | --- | --- | --- |
| Page margin (`OmniInset.page`) | 16 | 24 | 32 | 32 |
| Reading width (list, detail, form, settings, sheets) | full | 640 | 720 | 720 |
| Dashboard width (Home, Make) | full | full | 1040 | 1200 |
| Grid gutter (`OmniGap.grid`) | 12 | 16 | 16 | 24 |
| Home tile columns | 2 | 3 | 4 | 6 |
| Two panes (Devices, Automations, Settings) | no | no | list 360, detail fills up to 720 | list 400, detail fills up to 720 |
| Sheet width | full | 640, centred | 640, centred | 640, centred |
| Bottom space | system inset + 24, or floating button clearance | same | same | same |

Content beyond the reading width centres on the page, and the page background fills the rest. A full-screen tool ignores the widths and uses the whole window.

### Type scale

Every role has a line height, so two-line rows and paragraphs space evenly. Today `body`, `caption`, `section`, `label` and `bodySmall` have none, which leaves line spacing to the font's own metrics (about 1.17), tight for wrapped subtitles.

| Role | Size / line | Weight | Used for | Today |
| --- | --- | --- | --- | --- |
| `display` | 36 / 44 | 500, tabular | Large readings: a timer, a thermostat | `displaySmall` 36, no line |
| `headline` | 32 / 40 | 600 | Open page title | `headlineLarge`, `largeTitle` |
| `reading` | 28 / 36 | 600, tabular | Hero state ("On · 60%") | `reading`, `heroTitle`, `headlineMedium` |
| `title` | 22 / 28 | 600 | Collapsed page title, sheet and dialog title | `titleLarge`, `screenTitle`, `pageTitle` |
| `heading` | 18 / 24 | 600 | Section header, card and tile name | `section`, `cardTitle` |
| `step` | 18 / 28 | 500 | Words of a rule step in the editor | `step` |
| `bodyLarge` | 16 / 24 | 400 | Row titles, paragraphs | `body` |
| `bodyStrong` | 16 / 24 | 600 | Emphasis in a paragraph | `bodyStrong`, `titleMedium` |
| `button` | 16 / 24 | 600 | Button labels | `button` |
| `body` | 14 / 20 | 400 | Subtitles, summaries, helper text, captions | `caption`, `bodySmall`, `number` |
| `label` | 14 / 20 | 600 | Chips, segments, small actions | `label`, `titleSmall` |
| `labelSmall` | 12 / 16 | 600 | Navigation labels, tags on cards; block headings with 0.8 tracking | `navLabel`, `labelMedium`, `blockHeading` |
| `mono` | 14 / 20 | 400 | Terminal and code | `mono` 12 |
| `monoSmall` | 12 / 16 | 400 | Packet logs | `mono` |

That is 14 roles in place of 25 names. Tabular figures become `.tabular` on any role rather than separate styles. Nothing in front goes below 14, and 12 stays for navigation labels and tags. Text scales with the system size and rows grow instead of clipping.

### Shape

The corner scale stays (4, 8, 12, 16, 20, 24, 28, full). Component placement:

| Component | Radius | Change |
| --- | --- | --- |
| Card, tile, grouped list card, disclosure | 24 | none |
| Hero card, sheet top, dialog | 28 | none |
| Rule editor block | 20 | none |
| Banner | 16 | none |
| Text field, icon box | 12 | none |
| Search field | full | from 12, so search reads apart from a form field |
| Button, chip, segment, segmented track | full | none |
| Tooltip | 8 | none |
| Skeleton | the shape of what it stands for | today row skeletons are rounded cards while rows are flat (`add-dark`) |

### Surfaces and elevation

Depth is tone, one step lighter per level, and shadows stay on what floats.

| Level | Dark | Light | Used for |
| --- | --- | --- | --- |
| 0, `background` | #0D0F12 | #F5FAF8 | The page |
| 1, `bar` and `sheet` | #14171C | #EBF1EF | Navigation bar, sheets |
| 2, `card` | #1A1E24 | #E3EAE8 | Cards, tiles, grouped lists, fields, chips |
| 3, `raised` | #222831 | #D7DFDD | Icon boxes, segmented track, skeleton bones, a pressed card |
| 4, `highest` | #283039 | #CDD6D3 | A control on a card, the switch track off |
| Shadow 0 8 24 at 35 % | yes | yes | Floating button, sheet, dialog, menu only |

Rule: one level per nesting. A card on the page is level 2, a control on that card level 3. A card never sits on a card. A disclosure inside a disclosure draws flat as a row, as it does today.

### Colour roles

Values are today's palette except the two marked new. Contrast was measured for each pair the screens draw.

| Role | Dark | Light | Pair checked | Dark ratio | Light ratio |
| --- | --- | --- | --- | --- | --- |
| `text` | #E8ECF1 | #161D1C | on background, on card | 16.2, 14.1 | 16.2, 14.0 |
| `muted` | #959FAD (new, from #8B95A3) | #3F4947 | on background, card, raised, highest | 7.2, 6.3, 5.5, 5.0 | 8.8, 7.6, 6.9, 6.3 |
| `outline` (new) | #717B8A | #727E7C | field and ghost button edge, segmented track, switch off, on background and card | 4.5, 3.9 | 4.0, 3.5 |
| `outlineVariant` | #2A313B | #C5CFCC | dividers and decorative edges only | 1.5 | 1.5 |
| `accent` | #00F5D4 | #006A60 | on background | 13.7 | 6.2 |
| `onAccent` | #00382F | #FFFFFF | on accent (primary button) | 9.3 | 6.2 |
| `accentSoft` / `onAccentSoft` | #12403A / #9FF3E6 | #A5F2E3 / #00201C | selected chip, segment and row | 9.0 | 13.4 |
| `bad` / `badSoft` | #FF6B6B / #3A1616 | #BA1A1A / #FFDAD6 | error text on its container | 5.8 | 5.0 |
| `warn` / `warnSoft` | #FFB547 / #3A2E12 | #7A5900 / #FFDEA6 | warning text on its container | above 7 | above 5 |
| `info` / `infoSoft` | #9FE0FF / #12303A | #00639B / #CDE5FF | info text on its container | 9.7 | 5.0 |
| Step colours (`trigger`, `condition`, `flowControl`) and their soft containers | unchanged | unchanged | text in editor blocks | checked in `docs/ui/design-v2.md` | same |
| Automation card colours | unchanged | unchanged | white on each | 6.0 to 8.2 | same |

Two rules come with the roles. Online is the accent, and not answering is `muted` plus the word and an icon, never colour alone. The full accent fill is kept for the one primary action on a screen and for an on state (the power button, a tile that is on). Everything selected uses `accentSoft` with `onAccentSoft`, plus a check where the choice is one of many.

### State layers

An overlay of the content colour on the surface, so every pressable thing reacts the same way in both themes.

| State | Overlay |
| --- | --- |
| Hover | 8 % |
| Focus | 10 %, plus a 2 dp `accent` focus ring outside the shape |
| Pressed | 10 % |
| Dragged | 16 % and the level 4 surface |
| Selected | `accentSoft` container, `onAccentSoft` content |
| Disabled | content at 38 %, container at 12 %, no outline change |

Today `OmniFilterChip`, `OmniSegmented` and the selected `OmniListRow` each choose their own selected colours, and the theme's `chipTheme` uses the full accent.

### Icon sizes

| Token | Size | Used for |
| --- | --- | --- |
| `OmniIconSize.inline` | 16 | Inside a caption or a status line |
| `OmniIconSize.control` | 20 | Inside a button, chip, segment or field |
| `OmniIconSize.standard` | 24 | Rows, header actions, remote keys, the navigation bar |
| `OmniIconSize.box` | 40 container, 24 glyph | The icon box of rows, tiles and disclosures |
| `OmniIconSize.feature` | 48 | Empty states, centred heroes |
| `OmniIconSize.power` | 72 button, 32 glyph | The hero power button |

These six replace 19 raw sizes. A glyph that draws small inside its box, such as play or pause, is sized by its box, not by its font size.

### Touch targets

| Token | Size | Used for |
| --- | --- | --- |
| `OmniTarget.min` | 48 by 48 | Every tappable thing, with its hit area grown when the visual is smaller (a 40 dp chip) |
| `OmniTarget.primary` | 56 high | Primary buttons, scene run buttons, remote keys, sliders |
| `OmniTarget.dpad` | 64 per arrow, 100 OK | The D-pad |
| `OmniTarget.power` | 72 | Hero power |
| `OmniTarget.spacing` | 8 | Least space between two separate targets |

These match today's `target`, `targetLarge` and power sizes. The change is that remote keys, time picker arrows and workbench toolbar chips use them too, through the components below, and that the spacing between targets becomes a token.

### Motion

| Token | Duration | Curve | Used for |
| --- | --- | --- | --- |
| `OmniMotion.state` | 150 ms | standard | Colour, opacity, a switch, a ripple fading |
| `OmniMotion.expand` | 200 ms | standard | A disclosure opening, a row growing |
| `OmniMotion.enter` | 250 ms | decelerate | A banner, a snackbar, a chip appearing |
| `OmniMotion.sheet` | 300 ms | decelerate in, accelerate out | Sheets and dialogs |
| `OmniMotion.page` | 400 ms | decelerate in, accelerate out | Moving between pages |
| `OmniMotion.springDefault` | settles about 400 ms | spring | Things that move under the finger: a tile pressed, a drag |

The durations exist today as `fast`, `standard`, `slow`, `medium` and `long`. Naming them by job stops a screen picking 200 for a sheet on one page and 300 on the next. Everything is instant under reduced motion through `OmniMotion.of`, as now.

### Breakpoints

`OmniWidth` gets a fourth class, `large`, from 1200 dp, and becomes the only place width decisions are made. Page margin, reading width, gutter, tile columns and pane layout all read from it. The local breakpoints in `learn/lesson_page.dart`, `fun/your_home_page.dart` and `home/run_section.dart` move onto it.

### What changes from today and why

| Change | Today | Proposed | Why |
| --- | --- | --- | --- |
| Component outside margins | 12 below cards, heroes and disclosures; 12 above headers without an action | None. The layout places every gap | Additive margins are why section gaps range from 10 to 48 dp |
| Section gap | Whatever the page adds | 32 above every section header, 8 below | Common guidance puts more space between groups than within them, about two to four times the item gap, so the grouping reads without lines |
| Item gap | 8 or 12, chosen per page | 12 on a phone, the grid gutter on wider screens | One answer for "next card" |
| Start inset of headers and rows | 2 dp | 0 | Headers, row text, fields and paragraphs share one left edge |
| Page margin | 16 at every width | 16, 24, 32 by width class | Wider screens need wider margins to keep the content in proportion |
| Content width | Full window | 720 reading, 1040 to 1200 dashboard | Lines over about 80 characters are hard to read and rows become hard to scan from label to value |
| Line heights | None on body, caption, section, label | 24 on 16, 20 on 14, 24 on 18 | About 1.4 to 1.5 times the size for body text is the common default for readable paragraphs and evenly spaced two-line rows |
| Row subtitle | One line, then an ellipsis | Two lines by default, three at large text | Front-facing text should never be cut off |
| Control edge colour | `line`, 1.5:1 | `outline`, 3.5 to 4.5:1 | Field and button boundaries need 3:1 to be seen as controls |
| Muted text (dark) | #8B95A3, 4.41:1 on `highest` | #959FAD, 5.0:1 | Text needs 4.5:1 on every surface it sits on |
| Selected | Full accent on chips, soft elsewhere | Soft everywhere | One meaning for the full accent: the main action or an on state |
| Search field radius | 12 | full | Search reads apart from a form field |
| Icon sizes | 19 raw values | 6 tokens | |
| Text styles | 25 names | 14 roles with line heights | Duplicates (`screenTitle`, `pageTitle`, `titleLarge`) let screens drift |
| `OmniSpace.xxl` | 40 | 32, with 48 as `xxxl` | Keeps every step on the 8 dp rhythm. 3 uses move |

## Component catalogue

Each component owns one job. A screen that needs that job uses the component, and a component that does not fit gets a variant here rather than a private copy in the screen. New components are marked.

| Component | Variants | Tokens it uses | Job it owns |
| --- | --- | --- | --- |
| `OmniPageScaffold` (today inside the templates) | tab root, pushed, modal (cross), tool | page margin, reading width, `pageTop`, bottom space, `bar` | Safe areas, width class, margins, content width, floating button clearance, the bottom bar slot |
| `OmniPageHeader` (from `OmniScreenTitle` and the `OmniPage` header) | large collapsing (32 to 22), small (22), hero-led (Home) | `headline`, `title`, `standard` icons, `min` target | Back or close, title, up to three header actions then a More menu, the house switcher slot under the title on per-house tabs |
| `OmniSection` (new) | with header, with header and action, with header and count, untitled | `section`, `header`, `heading` | A group of blocks with its header and the gap above it. The only place section spacing is decided |
| `OmniSectionHeader` | plain, action, count | `heading`, `label`, `min` target | The words above a section. Same left edge as the content, action text ends on the content's right edge |
| `OmniListRow` | one line (56), two lines (72), three lines; leading icon box, avatar or none; trailing value, status dot, switch, chevron, check, action text | `bodyLarge`, `body`, `box`, `row` inset, `outlineVariant` divider | One thing that opens, toggles or is picked. Divider between rows, never after the last |
| `OmniListGroup` (new) | grouped card (settings, options), plain collection (devices, apps, packets, sheets) | `card`, 24 radius, `row` inset | A run of rows. Groups hold related settings; collections hold many things of one kind |
| `OmniCard` | plain, tappable, highlighted | `card`, `card` inset, 24 radius | A block of mixed content that is not a row |
| `OmniHeroCard` | state (with power), reading (with chart), centred (tag, pairing), problem | `reading`, `body`, hero radius, `power` | The one state of the thing on a detail page. Never repeats the page title |
| `OmniTile` | device, room, scene run button, add kind | `heading`, `body`, `grid` gutter, equal height per row | One thing in a grid. Every tile in a row takes the height of the tallest |
| `OmniDisclosure` | top level, nested | `heading`, `body`, `box`, `expand` motion | Everything secondary on a page, closed by default |
| `OmniButton` | primary, ghost, danger, destructive, text | `button`, `primary` target, `button` inset, `outline` | Actions. One primary per screen. Labels never wrap: a long label moves the bar into its stacked layout |
| `OmniIconAction` | plain, selected, with badge | `standard`, `min` target | Header and row icon buttons |
| `OmniActionBar` | one, two (ghost and primary), three (back, skip, primary), stacked above 130 % text | `inline` gap, `primary` target | The commit row of forms, editors, steps and sheets. All buttons in it share one height |
| `OmniTextField` (new) | text, number, secret, multiline, with unit suffix | `field` radius, `outline`, `body`, `control` icons, `text` gap for helper and error | Every text input, with label above the field, helper or error below |
| `OmniSearchField` (new) | page search, filter in place | full radius, `control` icon, `body` | The one search look, with a clear button |
| `OmniFormRow` (new) | field, picker (opens a picker sheet), stepper | `field` gap, `body`, `outline` | A labelled value in a form. Replaces the outlined dropdown with its label on the border |
| `OmniChip` (from `OmniFilterChip` and `OmniStatusChip`) | filter, choice, status, action (add) | `label`, `chip` inset, `min` target, selected rule | One choice or status |
| `OmniChipRow` (new) | scrolls (filters), wraps (choices that must all show) | `inline` gap, page margin | A run of chips. A scrolling row runs to the screen edge with the page margin as its first and last inset, so a chip is never cut by the margin. A wrapping row balances its lines |
| `OmniSegmented` | two to four short labels | `label`, `chip` inset, full radius, selected rule | Switching views of one page. Five or more, or labels over about 12 characters, use a chip row |
| `OmniBanner` | info, warning, error, setup (a step still to take, one button), with action | `body`, `card` inset, 16 radius | Something the user should know about the page. Never repeats what the hero says |
| `OmniSheet` / `SheetTemplate` | plain, with pinned search, with action bar, prompt, picker | sheet radius, `card` inset, sheet width, bottom inset | Sheets, with the last widget above the system bar |
| `confirm` dialog | normal, destructive | `title`, `bodyLarge`, dialog radius, 560 width | The one yes or no question |
| `OmniEmptyState` | page, compact (filtered or inside a section) | `feature` icon, `heading`, `body` | Nothing to show yet, with the action that fixes it |
| `OmniPageSkeleton`, `OmniListSkeleton`, `OmniTileGridSkeleton` | page, rows, tiles | the shapes of the real rows and tiles | Loading. Never a centred spinner for a whole page (7 `CircularProgressIndicator`s remain) |
| `OmniErrorState`, `OmniErrorBanner` | full page, banner over cached content | `body`, Try again | A failure, in plain words |
| `OmniProblem` (new) | not answering, needs pairing, needs a permission | hero `problem` tone, `body`, one recovery button | The single pattern for "this thing has a problem": the hero says what is wrong, one recovery button sits under it, extra fixes go in a row group. No second banner with the same words |
| `StepFlow` | step, done step | `OmniStepBar`, `heading`, `body`, `OmniActionBar` | Guided setup. Every step has content in its body (hero, fields or a list), not only a heading |
| `OmniSwitchRow` (new) | with subtitle, with status | `OmniListRow` with a trailing switch, whole row toggles | A setting that applies at once |
| `OmniSliderRow` (from `OmniLabelledSlider`) | plain, warmth gradient, with value | `primary` target, `bodyLarge` | A level. Sends on release |
| `OmniRemoteKey` (new, from `TvKeyButton`) | icon, word (for keys with no clear icon: Vol, CH, Input), icon and word (Back, Menu); `OmniDPad` with OK | `primary` target, `standard` icon, `label`, `dpad` | Every remote: TV, IR, phone. One key shape per row, icons at one size |
| `OmniToolBar` (new) | top (undo, redo, more), bottom (run controls) | `bar` surface, `min` target, `inline` gap | The chrome of a full-screen tool |

## Component hierarchy and states

For each component: what the eye should land on first, the states it must draw, and what a screen reader hears. "Today" notes what the audit saw where it differs.

### Page header

- **Hierarchy.** The title is the loudest text on a pushed page until the hero scrolls into view. Header actions are quiet icons in `muted`, except a set favourite. At most three actions; the rest go in More. The house switcher sits under the title on the three per-house tabs only.
- **States.** Open (32), collapsed (22, fades in as the body scrolls), with a pinned filter row. Loading shows the known name or the kind ("Automation"), never an id.
- **Screen reader.** The title is a header. Each action says its job ("Search automations", "What needs you, 4").
- **Today.** Home has four actions and no title, Devices two, Automations two, Make two, Settings one, and the house switcher sits in Home's hero, on its own line on Devices, and nowhere on Automations (`home-dark-top`, `devices-dark`, `automations-dark`). The TV page carries power in the header while every other device carries it in the hero.

### Section and section header

- **Hierarchy.** The header (18/24, 600) reads after the hero and before row titles (16). A count is `muted`; an action is accent text whose right edge lines up with the content's right edge.
- **States.** Plain, with count, with action. No empty state of its own: an empty section shows a compact empty state under its header, or is hidden.
- **Screen reader.** A header, then its action as a button ("Favourites, heading", "Edit, button").
- **Today.** The action ends 16 dp inside the cards' edge (`home-dark-4`). The gap above it varies from 10 to 48 dp (top issue 5).

### List row and list group

- **Hierarchy.** Title, then the trailing value or state, then the subtitle. The icon box is the quietest part. A status dot never stands alone: the subtitle says the same thing in words.
- **States.** Enabled, pressed (state layer), selected (soft accent and a check), disabled (38 %), loading (a skeleton the same height and shape), with an inline error under the subtitle in `bad`.
- **Grouping.** Related settings share one grouped card. A long list of one kind is a plain collection with dividers that start at the text, and no divider after the last row.
- **Screen reader.** Title, subtitle, value and state in one label, then the hint ("Opens it", "Double tap to toggle").
- **Today.** Four list styles (top issue 9). Trailing items mix a switch, "Set up", "Not yet" and a chevron in one group (`settings-places-dark`) and "Run" with chevrons (`phone-dark`). Rooms rows have no icon box, so their text starts at another edge (`settings-rooms-dark`). The step library keeps a divider under its last row (`step-library-dark`).

### Card, tile and hero

- **Hierarchy.** On a hero the state is the loudest thing ("On · 60%", "Not answering"), the power button second, the subtitle third. On a tile the name and its state reading lead; the chevron is quiet.
- **States.** Off, on (accent tint), not answering (dimmed plus the word), pending (a busy bar), pressed (spring scale), loading (skeleton of the same size).
- **Grouping.** Tiles in a row take one height. A tile never repeats the section title.
- **Screen reader.** "Desk lamp, Not answering, Opens it" as today, with the power target announced separately.
- **Today.** The hero says only "On" on the generic device page (top issue 2) and repeats the page title on lessons and samples (top issue 15). Tiles differ in height in one row (`home-dark-4`). In light mode an on tile is a grey-teal close to the off tiles, so on and off read alike at a glance (`home-light`).

### Disclosure

- **Hierarchy.** Title, then the summary that answers the first question, then the chevron.
- **States.** Closed (default), open, nested (flat as a row), with a count in the summary, loading (summary "Loading", not a spinner).
- **Screen reader.** "Activity, 5 changes today, collapsed, button". Already right today.

### Buttons and the action bar

- **Hierarchy.** One primary (full accent) per screen, in the action bar for forms, editors, flows and sheets, or under the hero for a detail page's one recovery step. Ghost for the second action. Text buttons only inside a row or section header. Destructive actions are red outlined in the page and red filled in the confirm.
- **States.** Enabled, pressed, focused (ring), disabled with the reason shown above the bar ("Look for it, or type its IP address, first."), busy (label replaced by a progress bar in the button, the button keeps its size).
- **Layout.** All buttons in a bar share one height and one label size. A label that does not fit moves the bar to its stacked layout, it never wraps inside the button.
- **Today.** Two primaries on the add form (`add-bulb-form-dark`), three heights in the setup bar (`onboarding-setup-dark`), three disabled styles on Security (`settings-security-dark`).

### Text field, search field and form row

- **Hierarchy.** The label above the field, the value in `bodyLarge`, helper or error under it in `body`. Search is a pill with a magnifier and a clear button, different from a form field so the two are never confused.
- **States.** Empty, focused (accent outline), filled, error (red outline, the message under the field, announced), disabled, read only.
- **Screen reader.** The label is the field's name. The error is read when it appears.
- **Today.** Three search shapes (top issue 14), a dropdown with its label on its border, and 8 dp between two fields of one form.

### Chip, chip row and segmented control

- **Hierarchy.** Chips are secondary to the content they filter. The selected chip is soft accent with a check, never full accent.
- **States.** Unselected, selected, disabled, with a count, with a status dot.
- **Layout.** A filter row scrolls edge to edge. A choice row that must show every choice wraps into balanced lines (days as Mon to Sun in one row of seven at 40 dp each, or two rows of four and three). A segmented control takes two to four short labels.
- **Screen reader.** "Weekdays, selected, 2 of 3".
- **Today.** Cut chips, orphans and wrapped segments (top issue 15).

### Banner

- **Hierarchy.** Under the header and above the hero only for something about the whole page. Icon, message, one action.
- **States.** Info, warning (live region), error (live region, with Try again), setup (a step the user still has to take, with one button).
- **Today.** The TV's setup cards are a fourth style with a bold first line and an outlined button, placed between disclosures (top issue 8). The Add page's discovery banner has more space under its text than above it (`add-dark`).

### Sheet, picker and dialog

- **Hierarchy.** Title, then the pinned search or summary, then the choices, then the action bar. The handle is visual only. A picker of one choice has no action bar and commits on the row tap (Decision 13).
- **States.** Loading (rows skeleton), empty (compact empty state), error (banner with Try again), with the keyboard up (the action bar rides above it), and a disabled row that still answers a tap with why it cannot be picked.
- **Today.** Rows in the trigger picker run under the gesture bar (`trigger-picker-dark`). The workbench uses a dialog for a one-field prompt and two more dialogs in the program list (top issue 10).

### Empty, loading and error states

- **Hierarchy.** An empty state leads with what is missing and offers the fix as its one button. A loading state has the shape of what is coming. An error says what happened in plain words and offers Try again.
- **Today.** Mostly consistent through the templates. Seven files still show a centred spinner (`settings/update_rows.dart`, `home/run_section.dart`, the LED strip page, `tv/tv_mirror.dart`, `tv/tv_screen.dart`, `tv/tv_mouse.dart`, `add/add_page.dart`). Add's skeleton rows are rounded cards while the rows they stand for are flat (`add-dark`). The desktop's empty Home centres its message over left-aligned discovery rows (`desktop-home-empty-dark`).

### Problem state (new)

- **Hierarchy.** The hero names the problem in words and the likely cause. One recovery button sits directly under the hero. Other fixes (find it on the network, add its key) are rows in a group below. Nothing else on the page repeats the problem.
- **States.** Not answering, needs pairing, needs a key, needs a permission, asleep.

### Control rows: switch and slider

- **Hierarchy.** The label, then the value ("60%"), then the control. The whole row toggles a switch.
- **States.** On, off, unknown (no switch: an action row "Turn on" and "Turn off", because a switch that shows off for a state nobody read is wrong), disabled, pending (the switch moves at once and a busy bar shows until the device answers, with a revert and a snackbar on failure).
- **Haptics.** A light tick on every toggle and on a slider's release. Today only six files use haptics (`design/colour_wheel.dart`, `design/slider.dart`, `shell/shell.dart`, `tv/tv_remote.dart`, `workbench/workbench_canvas.dart`, `devices/device_controls.dart`), so a remote key buzzes and a tile's power toggle does not.

### Remote key and D-pad

- **Hierarchy.** The D-pad is the centre. The six keys under it are the next most used. Everything else is behind More buttons.
- **Key faces.** An icon where one is clear (back, home, mute, play or pause, power), a word where none is (Vol, CH, Input, 123), never both on one row unless every key in the row has both. Every glyph at 24 dp.
- **States.** Pressed (state layer plus a tick), long press (repeat for volume and arrows), sending, disabled while the device does not answer.
- **Screen reader.** Each key says its action ("Volume up"). Already right on the TV page.

### Step flow and step bar

- **Hierarchy.** The step's heading, then why, then the step's content, then the bar. The step bar under the title is quiet.
- **States.** Step, step waiting (busy, primary off with the reason), step failed (banner with Try again), done.

### Tool bar and tool page (new)

- **Hierarchy.** The canvas is the content. One bar at the bottom holds the current mode's actions, replacing the part bar, the run bar and the navigation bar.
- **Labels.** Parts are named the way a person names them ("LED 1", "Button 1"), never by engine id.

## Page shapes

Every screen maps onto five page shapes and three overlays. The eight template widgets stay and become the code for these shapes, plus one new template for tools.

| Shape | Template widgets | Anatomy |
| --- | --- | --- |
| List page | `TabPage` (list mode), `ListPage` | Header (large title, actions, house switcher on per-house tabs), pinned filters, sections of groups or collections, floating button clearance. Two panes from expanded width |
| Detail page | `DetailPage`, `DetailPage.custom` | Header (title, star, More), banners, hero, the thing's main controls, then disclosures in the standard order: Automations, Activity, More settings |
| Form or flow page | `FormPage`, `FormPage.instant`, `EditorPage`, `StepFlow` | Header (small title for editors, step bar for flows), field groups under section headers, the action bar pinned at the bottom (not for instant settings) |
| Dashboard | `TabPage` (dashboard mode) | Hero, status chips, tile grids per section with equal row heights, at most one notice. Dashboard width on large screens |
| Full-screen tool | `ToolPage` (new) | Small header with tool actions, the canvas edge to edge, an `OmniToolBar` at the bottom, the navigation bar hidden while the tool is open |
| Overlays | `SheetTemplate`, `PromptSheet`, `PickerSheet`, `confirm` | Sheet, one-field prompt, pick one from a list, yes or no |

Every gap inside a shape comes from the gap roles: `pageTop` under the header, `section` between sections and after the hero, `header` under a section header, `item` between cards, `field` between fields.

### Every screen and its shape

| Screen | Files | Template today | Shape | What the move fixes |
| --- | --- | --- | --- | --- |
| Home | `home/home_screen.dart`, `empty_home.dart`, `home_hero.dart`, `run_section.dart`, `room_tile.dart` | `TabPage`, `TabPage.custom` | Dashboard | Equal tile heights, room tiles on the grid, "Not answering" as an `OmniProblem` row |
| Home sheets: quick control, room, favourites, needs you, house switcher, mode | `home/quick_sheet.dart`, `room_tile.dart`, `home_screen.dart`, `house_switcher.dart`, `mode_picker.dart` | `SheetTemplate`, `showPickerSheet` | Overlay | Selected rule, divider after the last row removed |
| Search | `home/search_page.dart` | `ListPage` | List | `OmniSearchField`, sentence-case suggestions |
| Logbook, energy, your activity | `home/logbook_page.dart`, `energy_card.dart`, `fun/your_home_page.dart` | `ListPage`, `DetailPage` | List, Detail | Local breakpoints onto `OmniWidth` |
| Automations | `automations/automations_screen.dart` | `TabPage.custom` | List | Equal card heights per row, sections through `OmniSection` |
| Rule editor and new from a template | `automations/rule_editor.dart`, `automation_page.dart`, `new_automation.dart` | `EditorPage` | Form or flow | Block gaps from `item`, the connector centred on the block icon, Pretend inside the block's own action row |
| Block pages, Keep | `automations/rule_blocks.dart` | `FormPage` | Form or flow | |
| Trigger, condition and step pickers | `automations/pickers.dart`, `trigger_pickers.dart`, `condition_pickers.dart`, `phone_pickers.dart`, `step_forms.dart`, `timer_forms.dart` | `ListPage`, `SheetTemplate` | List, Overlay | `OmniChipRow` for filters and days, time picker on `OmniTarget` |
| Step library, parameter, look, link, capture scene, type it sheets | `automations/library_sheet.dart`, `form_parts.dart`, `look_picker.dart`, `link_sheet.dart`, `capture_scene.dart`, `type_it_page.dart` | `SheetTemplate` | Overlay | |
| Scenes list and editor | `automations/scenes.dart` | `ListPage`, `EditorPage`, `DetailPage` | List, Form or flow | |
| Test run, run detail, review | `automations/test_run.dart`, `review_page.dart` | `DetailPage` | Detail | |
| Run diagram | `automations/diagram/run_view.dart` | `OmniPage` | Full-screen tool | |
| Removed, suggestions, waiting, share, follow the sun | `automations/removed_page.dart`, `suggestions_page.dart`, `waiting_page.dart`, `share_automation.dart`, `sun_lighting_page.dart` | `ListPage`, `FormPage` | List, Form or flow | |
| Devices | `devices/devices_screen.dart` | `TabPage.custom` | List | Two subtitle lines, reading width, detail pane up to 720 |
| Light, plug, phone and other device pages | `devices/device_page.dart`, `open_device.dart`, `device_controls.dart`, `light_panels.dart`, `capability_control.dart`, `device_sections.dart` | `DetailPage` | Detail | `OmniProblem`, `OmniSwitchRow`, preset colours as tokens |
| Sensor, weather, history chart | `devices/sensor_page.dart`, `weather_page.dart`, `history_chart_page.dart` | `DetailPage` | Detail | |
| TV: remote, apps, screen, tools | `tv/tv_page.dart`, `tv_remote.dart`, `tv_apps.dart`, `tv_screen.dart`, `tv_system.dart`, `tv_files.dart`, `tv_console.dart`, `tv_widgets.dart` | `DetailPage.custom`, `SheetTemplate` | Detail | `OmniRemoteKey`, `OmniDPad`, app badge colours as a token set |
| TV mirror, TV settings keys | `tv/tv_mirror.dart`, `tv_settings.dart` | `DetailPage`, `ListPage.custom` | Full-screen tool, List | |
| Phone remote, IR remote, IR add | `tv/phone_remote.dart`, `ir/ir_remote_page.dart`, `ir/ir_add_page.dart` | `DetailPage`, `StepFlow` | Detail, Form or flow | One D-pad |
| Speaker, media library, cast | the speaker page in `media/`, `media/library/*`, `media/cast_sheet.dart` | `DetailPage`, `ListPage`, `SheetTemplate` | Detail, List, Overlay | |
| LED strip, music sync, moving scenes | the LED strip page, `lights/*` | `DetailPage`, `FormPage` | Detail, Form or flow | |
| Board, add a pin, board sheets | `boards/board_page.dart`, `add_pin_page.dart`, `pin_sheet.dart`, `board_extras.dart`, `firmware_sheet.dart`, `usb_board.dart`, `part_automations.dart` | `DetailPage`, `FormPage`, `StepFlow`, `SheetTemplate` | Detail, Form or flow, Overlay | `OmniProblem`, address under More settings |
| Tags list, tag page, write sheet | `tags/tags_page.dart`, `tag_page.dart`, `write_tag_sheet.dart` | `ListPage.builder`, `DetailPage`, `SheetTemplate` | List, Detail, Overlay | Sentence-case hero caption |
| Device sheets: host key, room, settings, find again | `devices/host_key_sheet.dart`, `device_sections.dart` | `SheetTemplate`, `showPickerSheet`, `showPromptSheet` | Overlay | |
| Add | `add/add_page.dart` | `ListPage.custom` | List | Skeleton rows shaped like the rows, add kinds as a compact grid |
| Add by hand, kinds, sensor kinds, light app import | `add/add_by_hand_page.dart`, `add_sensor_page.dart`, the light app import page | `ListPage`, `FormPage` | List, Form or flow | `OmniTextField`, `OmniFormRow`, one primary |
| Guided steps, phone, cloud account | `add/guided_steps_page.dart`, `add_phone_page.dart`, the cloud account steps | `StepFlow` | Form or flow | |
| Name, pair, room sheets | `add/name_sheet.dart`, `pair_sheet.dart`, `room_field.dart` | `SheetTemplate`, `showPromptSheet` | Overlay | |
| Make | `make/make_screen.dart` | `TabPage` | Dashboard | Single-row cards become grouped lists |
| Sample programs and sample | `tools/samples_page.dart`, `sample_flash.dart` | `ListPage.builder`, `DetailPage`, `SheetTemplate` | List, Detail | Hero without the repeated title, board choice as a chip row, part icons by part |
| Learn tracks, lesson, lesson code, build | `learn/learn_page.dart`, `lesson_page.dart`, `lesson_code.dart`, `lesson_build.dart` | `ListPage`, `DetailPage`, `EditorPage`, `SheetTemplate` | List, Detail, Form or flow | Hero without the repeated title, jump chips as a scrolling row |
| Workbench list and workbench | `workbench/workbench_list_page.dart`, `workbench_page.dart`, `part_props.dart`, `program_sheet.dart`, `accessible_wiring.dart` | `ListPage`, `OmniPage`, `OmniSheet`, `AlertDialog` | List, Full-screen tool | `ToolPage`, `OmniToolBar`, the two dialogs as prompt sheets, one name ("Workbench" on Make, "Simulator" on the page today) |
| Simulator | `simulator/simulator_page.dart` | `ListPage.custom` | Full-screen tool | Canvas colours stay in `sim_colors.dart`, moved under the design layer |
| Serial terminal | `tools/terminal_screen.dart` | `ListPage.custom` | Full-screen tool | `mono` role in place of 3 raw `TextStyle`s |
| Serial ports, Bluetooth scanner, network tools, calculators | `tools/serial_ports_page.dart`, `ble_scanner_page.dart`, `tools/network/*`, `tools/calc/*`, `tools_page.dart` | `ListPage`, `DetailPage`, `FormPage.instant` | List, Detail, Form or flow | |
| Settings | `settings/settings_screen.dart` | `TabPage` | List | Reading width and two panes on wide screens |
| Instant settings: appearance, alerts and modes, away lighting, backup, phone setup, security | `settings/appearance_page.dart`, `alerts_page.dart`, `away_lighting_page.dart`, `backup_page.dart`, `phone_access.dart`, `security_page.dart` | `FormPage.instant`, `OmniSheet` | Form or flow | `OmniSwitchRow`, sentence-case subtitles, security's three disabled buttons as one primary with the reason |
| Places, home location, hub | `settings/places_page.dart`, `home_location_page.dart`, `hub_page.dart`, `geo_place_page.dart` | `DetailPage`, `StepFlow`, `FormPage` | Detail, Form or flow | |
| Rooms, saved values, agents, connections, what is new, developer | `settings/rooms_page.dart`, `variables_page.dart`, `agents_page.dart`, `agent_access.dart`, `mqtt_page.dart`, `webhooks_page.dart`, `whats_new.dart`, `developer_page.dart`, `inspector.dart`, `shake_scene.dart` | `ListPage`, `ListPage.custom`, `SheetTemplate` | List | |
| Set up your home | `onboarding/home_setup.dart`, `start_options.dart` | `StepFlow` | Form or flow | Equal-height action bar, content in each step |
| First run | `home/first_run.dart` | raw `Scaffold` | Form or flow | `StepFlow` intro step |
| Help | `help/help_sheet.dart`, `screen_help.dart`, `setting_help.dart` | `SheetTemplate` | Overlay | Headings through `OmniSectionHeader` |
| Shell | `shell/shell.dart`, `tabs.dart`, `hub_banner.dart` | raw `Scaffold` | none | Rail and bar from `OmniWidth`, tool pages hide the bar |

### Findings per page

Severity: **blocks use**, **looks broken**, **inconsistent**, **polish**. Area: hierarchy, grouping and density, grid, labels and tone, information architecture (IA), interaction, states, accessibility (a11y), adaptive.

| Page | Severity | Area | Finding | Fix | Moves to |
| --- | --- | --- | --- | --- | --- |
| Speaker, LED strip, media library, cast, TV mirror, moving scenes, music sync | blocks use | IA | Built and tested, unreachable from any screen | Route each device kind to its page in `open_device.dart`; cast from the speaker and TV pages; mirror under TV tools; moving scenes and music sync under a colour light's More settings | Detail page |
| IR remote | blocks use | IA | Its page opens only right after adding | Route IR remotes to it from the Devices list | Detail page with `OmniRemoteKey` |
| Generic device page (two TV makes, media centre, streaming stick, renderer, cast speaker, computers, radio hub devices) | blocks use | hierarchy, labels | Hero card with only "On"; raw lowercase key buttons ("up", "ok", "back"); raw text field; dense sensor rows | Render `dpad_remote` with `OmniDPad` and `OmniRemoteKey`, `text_command` with `OmniTextField`, `sensor` with `OmniListRow`; give the hero a subtitle from the main reading or the room | Detail page |
| Weather | inconsistent | IA | Generic page, then a row to the weather page | Open the weather page directly | Detail page |
| New automation from a device, tag, sensor, idea or typed request | looks broken | interaction | Back asks "Discard this new automation?" before any change | Start a prefilled draft clean and ask only after an edit | Form or flow (editor) |
| Light page and every device page | looks broken | hierarchy, states | "Not answering" in the hero, again in a banner, then a ghost button and a flat row | `OmniProblem`: hero, one Try again, a group with Find it on the network | Detail page |
| Board | looks broken | labels, states | Raw address in the hero, "Wi-Fi" split across lines, text-button Try again in the hero | `OmniProblem`, address under More settings | Detail page |
| Home | inconsistent | hierarchy, grid | Four header actions and no title; tiles in one row differ in height; room tiles off the grid; "3 not answering" row with its icon flush to the card edge | Title collapses in when the hero scrolls; equal tile heights; rooms on the grid; the problem row as an `OmniProblem` row | Dashboard |
| Home (light) | polish | a11y | An on tile is a grey-teal close to the off tiles | The accent container for on, as in dark | Dashboard |
| Home (tablet) | inconsistent | adaptive | Room row half empty, content full width | Dashboard width, six columns at large | Dashboard |
| Automations | polish | grid, hierarchy | Grid rows take the taller card's height, leaving one card mostly empty; scene run button and rule switch differ in size and place | Content top-aligned; the run button and the switch in one trailing slot of one size | List page (cards) |
| Rule editor | inconsistent | grouping, grid | When block keeps an empty band and a right-aligned action; 24 dp and a stub connector between blocks, 8 dp before Add a step | Blocks `item` apart, connector centred on the block icons, Pretend as the block's last row | Form or flow (editor) |
| Rule editor (light) | polish | hierarchy | The not-answering warning in the Then block reads olive on mint and looks like the accent | Warning container under the row | Form or flow (editor) |
| Step library sheet | polish | grouping | Divider under the last row; When, Only if and Then icons in plain grey | No last divider; each icon in its step colour, as in the editor | Overlay (picker) |
| Trigger picker | looks broken | grid | Filter chips cut mid-word at the margin; rows under the gesture bar | `OmniChipRow` scrolling edge to edge; bottom inset | List page (picker) |
| Time trigger sheet | inconsistent | grouping, labels | "Every day" label above an "Every day" chip; "Sun" alone on a row; AM and PM in full accent | Seven days in one row; drop the label; soft selected | Overlay |
| Devices | looks broken | labels, a11y | Subtitles cut; status dot is colour only in the row | Two subtitle lines; the dot backed by the word | List page (collection) |
| Devices | inconsistent | IA | No header search; a find field under the segmented control, while Home's search opens a page | One rule: the header search filters the tab in place, Home's search finds across tabs | List page |
| Devices (tablet) | inconsistent | adaptive | Detail pane as narrow as the list | List 360, detail up to 720 | List page, two panes |
| TV remote | inconsistent | hierarchy, density | Two stacked segmented controls, 15 keys, typing, apps, a setup card and five disclosures in front; power in the header and in the grid | D-pad and six keys in front, the rest behind More buttons; one power, in the hero; setup cards as setup banners above the hero; D-pad or touchpad as a toggle on the pad | Detail page |
| TV remote, unpaired | inconsistent | hierarchy | Pair and Set up network debugging shown together | Pair first; the debugging step after pairing, as a setup banner | Detail page |
| TV apps | polish | labels | Lowercase "running"; Install APK chip on its own line; full accent selected chip | "Running"; Install as a header action; soft selected | Detail page tab |
| This phone | looks broken | states | Torch and Do Not Disturb switches show off while saying the state is not reported | Action rows "Turn on" and "Turn off" | Detail page |
| This phone | polish | grouping | "Run" text and chevrons mix as trailing items in one group | One trailing kind per group | Detail page |
| NFC tag | polish | labels, grouping | Lowercase hero caption; section header 12 dp under a button | Sentence case; `OmniSection` gaps | Detail page |
| Add | looks broken | labels, states | Subtitle cut; skeleton rows are rounded cards for flat rows; banner padding uneven; kinds as 108 dp tiles holding one word | Two lines; matching skeleton; banner insets; kinds as a compact grid of 72 dp tiles | List page |
| Add form for one light kind | inconsistent | hierarchy, grouping | Two primary-coloured buttons; fields 8 dp apart; dropdown label on its border | Look for it as ghost, Add as the one primary; `OmniFormRow`s `field` apart | Form or flow |
| Make | inconsistent | grouping | Each row in its own card | Grouped lists per section | Dashboard |
| Make and workbench | inconsistent | labels, IA | "Workbench" on Make, "Simulator" on the page it opens | One name | List page |
| Workbench | looks broken | labels, interaction | Engine ids in front ("LED led1", "Hold to press btn1"); "New circuit" as a dialog; three stacked bars; lesson link truncated; empty band over the canvas | Names a person uses; prompt sheet; one `OmniToolBar`; canvas fitted to the space; navigation bar hidden | Full-screen tool |
| Workbench program sheet | polish | labels | Every lesson has the same icon; "Writing your own code here comes later" as body text | Lesson number in the leading slot; the placeholder removed until it ships | Overlay |
| Sample program | inconsistent | hierarchy, grid | Hero repeats the title; paragraph 2 dp left of the headers; four boards in a wrapping segmented control; every part with the same icon | Hero with the board and status; one left edge; boards as a chip row; part icons by part | Detail page |
| Lesson | inconsistent | hierarchy, density | Hero repeats the title; seven jump chips in two rows; long accent-coloured paragraph in the hero | Hero with the track and progress; jump chips scroll; paragraph as body text | Detail page |
| Settings | polish | a11y | The phone setup row's dot is read as "Online" | Label the dot by what it means ("Running") | List page (groups) |
| Settings (tablet) | inconsistent | adaptive | Rows about 800 dp from icon to chevron | Reading width 720, or two panes | List page, two panes |
| Places and people | inconsistent | labels, grouping | Lowercase subtitles; four trailing kinds in one group; truncated subtitle | Sentence case; one trailing kind per group | Detail page |
| Home location | polish | grouping | Caption tight under the primary; "Or pick your city" 8 dp under it | `OmniSection` gaps | Detail page |
| Appearance | polish | grid | Colour dot is a circle where every other leading item is a rounded square | Swatch inside the icon box | Form or flow (instant) |
| Rooms | polish | grid | Rows without an icon box | Room icon box | List page |
| Alerts and modes, Backup | looks broken | labels | Lowercase, truncated subtitles | Sentence case, two lines | Form or flow (instant) |
| Security | inconsistent | hierarchy, states | Three disabled buttons in three styles under a banner saying what to do first | One primary (Choose sensors) until sensors exist, then Arm away as primary and the others ghost | Form or flow (instant) |
| Phone setup | polish | grouping | "Allow", "Settings", a check and a dot as trailing items in one group | Status in the subtitle, one trailing action kind | Form or flow (instant) |
| Developer | polish | a11y | Packet rows use the raw payload as their label, read out in full | A short label ("Sent, UDP, 23:54:38"), the payload as detail | List page |
| Set up your home | looks broken | hierarchy, states | Three button heights, primary label wraps, empty step body | Equal-height bar, stacked when long; each step shows its content | Form or flow (step) |
| Search | polish | labels | Leading chevron in the field; lowercase suggestion | `OmniSearchField`; sentence case | List page |
| Help sheet | polish | hierarchy | Headings are bold body text | `OmniSectionHeader` | Overlay |
| House mode sheet | polish | interaction | The only picker whose selected row fills | Soft selected with a check | Overlay (picker) |
| Desktop Home, empty | inconsistent | adaptive, labels | Centred empty state over full-width rows; raw addresses in front | Reading width; addresses behind the row | Dashboard |
| Every page | inconsistent | a11y | Control edges 1.5:1; muted on `highest` 4.41:1 | `outline` and the new muted | Tokens |
| Every page | not verified | a11y | 200 % text not run on the device in this audit | Batch 0 goldens at 100, 130 and 200 % | Harness |

## Visual refinement

How clean, calm and structured the screens look, once the behaviour above is settled. Today's app was built from the tree on 2026-12-15 and captured on a phone emulator at 427 by 952 dp, light and dark, with a home of one working light, one light that does not answer, a TV, the phone, one automation and one scene. The captures are in `~/scratch/visual-refine/now/`. They were set beside a hands-on walk of two of the home apps compared (`~/scratch/home-apps/`, here app A and app B with the walk's own shot numbers), measured from the screenshots and the screen dumps. The walk's homes held no devices, so device controls are compared with the apps' empty and list states and with app A's widget preview of its tiles (A-116). Every value below goes through a token or a component. No screen changes on its own.

### What the compared apps do that reads clean

- **Colour is rare.** On seven of their screens (A-44, A-66, A-98, A-116, B-60, B-64, B-100) strong colour covers 0.1 to 1.6 % of the screen, and any tint at all covers 0.3 to 6.4 % on all but B-60. Colour marks a switch that is on, a primary button, a warning line under a step ("Allow access to your location" in B-64) or the selected tab. App B's one exception is a gradient wallpaper behind its lists (B-60), which this doc already leaves out.
- **Three or four text sizes per screen.** Text lines measure 16 to 24 dp for body and subtitle text and 36 to 48 dp for the page title, with almost nothing between. Section headers ("Your automations" in A-44, "Starters" in A-48) are the same size as row titles or smaller, set apart by weight and space.
- **Titles in a regular or medium weight.** App A's large titles ("Add name" in A-48, "Household" in A-112) are regular weight. App B keeps a small bold title in the bar and uses bold only for the If and Then headings (B-64).
- **Bare glyphs in rows.** Rows lead with a 24 dp glyph in a quiet colour and no box, with the row text starting 58 to 80 dp from the screen edge (A-98, B-34). A filled circle appears only where the icon itself carries meaning, such as a partner app's own mark (A-32).
- **One card per group of rows.** Settings and pickers are runs of rows in one card with inset dividers (B-34, B-67, A-98). Where rows are separate cards they sit 8 dp apart (A-44) or 10 dp apart (B-63), close enough to read as one list.
- **Compact rows for things you run.** An automation is an 88 dp row with a name and a round run button (A-44), so four fit above the fold before the suggestions start. A tile in the widget preview is small, tinted only when on, with its state in a word under the name (A-116).
- **A quiet header.** Neither app puts a coloured card at the top of a tab. App A has an assistant pill, an add button and the account picture (A-11), app B the home's name with a switcher arrow (B-30).

They also get things wrong that Omni Den already gets right, listed under What Omni Den keeps.

### Today, measured

| Measure | Omni Den today | The two apps |
| --- | --- | --- |
| Text sizes on one screen | Five on Home and on Automations (32, 18, 16, 14, 12), with 18 at 600 for both section headers and card names | Three or four |
| Title weight | 600 at 32 on every tab and pushed page | Regular at 28 to 32, or a small bold bar title |
| Section header | 18 / 24 at 600, larger than the row titles under it | The size of a row title or smaller |
| Strong colour on screen | 22 % on Automations light and 24 % dark, 20 % on Home dark, 15 % on a light's page dark | 0.1 to 1.6 % |
| Any tint on screen (light theme) | 27 % on Home, 25 % on a light's page and on Automations, 31 % in the rule editor | 0.3 to 6.4 % |
| What colour means | The on state, the primary action, and also decoration: the Home hero's gradient and blur, the hero edge, each automation's whole card, the editor's block fills | The on state, the primary action, a warning |
| Surfaces, light theme | Cards #E3EAE8 are darker than the page #F5FAF8, so groups read as hollows, against the rule that each level is one step lighter | Cards lighter than the page (B), or one soft tone on white (A) |
| Row icon | A 40 dp filled box on every row, disclosure and settings entry | A bare 24 dp glyph |
| Tile | 191 by 120 dp, icon circle, chevron, name, a state line that wraps ("On · Warm white 2700 K · 90%"), a level fill from the left and a border when on | Small, a word for state, tinted only when on |
| Offline tile | Grey like an off tile, told apart only by the words "Not answering" | Not shown (no devices in the walk) |
| Automations above the fold | Two, as 191 by 220 dp cards in the automation's colour with white text | Four 88 dp rows |
| Pushed page header | Back and actions, then a 32 dp title on its own band, then the hero | A small title in the bar (B), or a large regular title (A) |
| Secondary blocks on a device page | Three disclosure cards 12 dp apart, each with its own 40 dp icon box | One group of rows |
| Corner radii | 24 on cards and tiles, 28 on the hero and sheets, full on buttons, chips and segments, 12 on fields | 16 to 28 on cards, full on buttons |
| Spacing | On the 4 dp grid: tiles 12 apart, 32 above a section, 8 under its header | 8 or 10 between cards, 0 between grouped rows, 10 to 78 between editor blocks (B-64) |

One defect showed up in the capture. On a light's page in dark, the Warmth slider's warm fill sits under its white label, about 1.4 to 1 where the label is covered (`light-dark`).

### Rules adopted

Ranked by how much each one changes how the app looks, most first.

1. **Colour marks state and the one primary action, and nothing else.** Decoration takes the most colour on today's screens, so taking it out does the most to calm them.
2. **An automation or scene is a row, and its colour lives in its icon circle.** A filled card per automation is the loudest block in the app, and a row keeps the person's colour while showing twice as many.
3. **Home opens on its title.** The greeting needs no frame, and the hero's 120 dp go to tiles.
4. **A tile is 72 dp high, laid out across, and says its state in a short phrase.** Twice as many things fit, and the detail ("Warm white 2700 K") belongs on the thing's page.
5. **In the light theme a card is lighter than the page.** The dark theme already raises a card by making it lighter, and doing the same in light makes a group read as one lifted block.
6. **A tab root uses four text sizes and a detail page five, and only the hero's reading is larger than the title.** Fewer sizes means each one carries meaning.
7. **Rows lead with a bare glyph.** A box behind every icon adds a second shape to every row without saying anything.
8. **A run of rows is one card.** Disclosures and single entries stacked as separate cards look like unrelated things.
9. **A pushed page puts its title in the bar.** On a thing's page the state is the news, so the hero is the loudest text.
10. **The rule editor's blocks are neutral, and the step colour marks the block's label, icon and connector.** The editor is the second most tinted screen today, and the colour still tells When, Only if and Then apart.
11. **A slider's label and value sit above its track.** A fill that runs under its own label cannot keep the label readable for every colour it shows.

### Token changes

Spacing, the gap and inset roles, touch targets, motion and breakpoints do not change.

Type, in `OmniText`:

| Role | Today | After | Used for after the change |
| --- | --- | --- | --- |
| `headline` | 32 / 40, 600 | 28 / 36, 500 | The open title of a tab root or a list page, and Home's greeting |
| `title` | 22 / 28, 600 | unchanged | The collapsed title, sheet and dialog titles, and now the title of every pushed detail page |
| `reading` | 28 / 36, 600, tabular | 32 / 40, 500, tabular | The hero's state only. Tiles say their state in `bodyMedium` |
| `heading` | 18 / 24, 600 | 16 / 24, 600 | Section headers only |
| `bodyStrong` | 16 / 24, 600 | 16 / 24, 500 | Tile, card, automation and disclosure names, and emphasis |
| `display`, `step`, `bodyLarge`, `button`, `bodyMedium`, `label`, `labelSmall`, `mono` roles | as in Type scale | unchanged | |

A tab root then shows 28, 16, 14 and 12. A detail page shows 22, 32 for the reading, 16, 14 and 12.

Colour, light theme (`OmniPalette.tealLight`):

| Role | Today | After | Checked |
| --- | --- | --- | --- |
| `background` | #F5FAF8 | #EEF2F1 | text 15.2, muted 8.2, accent 5.8, `outline` 3.7, `bad` 5.7, `warn` 5.7 |
| `card` | #E3EAE8 | #FFFFFF | text 17.1, muted 9.3, accent 6.5, `outline` 4.2, `warn` 6.4 |
| `bar` and `sheet` | #EBF1EF | #FFFFFF, with a `line` hairline above the navigation bar | as `card` |
| `raised` | #D7DFDD | #E9EEED | text 14.6, muted 7.9 |
| `highest` | #CDD6D3 | #DCE3E1 | the switch track off keeps its `outline` edge |
| `line` (outline variant) | #C5CFCC | #DDE3E1 | dividers only, 1.3 on white |
| `accentSoft` / `onAccentSoft` | #A5F2E3 / #00201C | #D3F1EA / #00201C | 14.3, and `accent` on it 5.4 |
| `heroTop`, `heroBottom` | #A5F2E3, #C9F3EA | retired | the hero is flat |
| `text`, `muted`, `outline`, `accent`, `onAccent`, `sliderFill` and the state colours | as in Colour roles | unchanged | |

Colour, dark theme (`OmniPalette.teal`):

| Role | Today | After | Checked |
| --- | --- | --- | --- |
| `accent` | #00F5D4 | #5FD9C6 (Decision 14) | 11.2 on background, 9.7 on card |
| `onAccent` | #00382F | unchanged | 7.6 on the new accent |
| `heroTop`, `heroBottom` | #134A43, #0F2E2A | retired | the hero is flat |
| Every other role | as in Colour roles | unchanged | |

State on tiles and the hero, from `mutedTint` and the palette:

| State | Container | Icon circle (40 dp) | Words |
| --- | --- | --- | --- |
| On | The thing's own colour (a light's colour, otherwise `accent`) mixed into `card` at 26 % in light and 16 % in dark, backing off until text holds 4.5 to 1. Today 20 % with a 38 % level fill and a border | The tint, solid, with its ink (`LightWhite.onWarm` 9.9 on a warm light, `onAccent` 6.5 light and 7.6 dark) | Name and state in `text`. On a lit tile `muted` falls to 4.4 in dark, so it is not used there |
| Off | `card` | `raised`, glyph in `muted` | State in `muted` |
| Not answering | `card` | `raised`, glyph in `muted` | A 16 dp link-off glyph, then "Not answering" in `muted`. Never red on a tile, since a lamp on a wall switch is often off by design |
| Pending | As the state it is moving to | As the state it is moving to | The busy bar along the bottom edge, as today |

Measured lit containers: a warm light #FFEDD9 (text 15.0) and an accent thing #BDD8D6 (text 11.4) in light, #3F372F (text 9.8) and #253C3E (text 9.9) in dark.

Shape and icons:

| Token | Today | After |
| --- | --- | --- |
| `OmniRadii.tile` | 24 | 20, so a 72 dp tile keeps its corners in proportion |
| `OmniIconSize.box` in rows | 40 container, 24 glyph, on every row | Used only by tiles, the hero and rows whose icon carries its own colour (an automation, a scene, an app badge), drawn as a circle. Other rows lead with `standard` 24 |
| Every other radius and icon size | as in Shape and Icon sizes | unchanged |

### Component changes

| Component | Today | After |
| --- | --- | --- |
| `OmniTile` | 120 dp, upright: icon circle, chevron, name, a state line that wraps, level fill from the left, border when on | 72 dp at least, across: the icon circle on the left (its 48 dp target switches the thing), name in `bodyStrong`, a short state ("On · 90%") in `bodyMedium`. No chevron, no level fill, no border. Tiles in a row keep one height |
| `OmniListRow` | A 40 dp icon box, text about 84 dp from the screen edge in a grouped card | A bare 24 dp glyph in `muted`, text 56 dp in from the card edge. The divider starts at the text and runs to the card's edge |
| `OmniListGroup` | Used by Settings. Disclosures and single entries are their own cards 12 dp apart | Every run of rows, disclosures included, is one group card with dividers. A disclosure row opens in place inside the group |
| `OmniPageHeader` | A 32 dp, 600 title on a band below the back arrow | Tab roots and lists: the 28 dp, 500 title on the actions' row, as Automations does today. Pushed detail pages: back, the 22 dp title and the actions on one 56 dp row. Home: the house switcher on the actions' row and the greeting as the title |
| `OmniSectionHeader` | 18 / 24, 600 | 16 / 24, 600 in `text`. Action in `label` and `accent`, count in `bodyMedium` and `muted` |
| `OmniHeroCard` | Gradient from `heroTop` to `heroBottom`, an accent edge, a blur on Home, a 28 dp reading | One flat fill: the on container when lit, in the thing's own colour as on its tile, and `card` when off or not answering. The reading is 32 / 40 at 500, the subtitle in `text` on a lit hero. Power stays 72 dp, `accent` when on and `raised` when off. Home has no hero |
| `OmniSliderRow` | Label and value inside a 56 dp track, under the fill | Label (`label`) and value (`bodyMedium`, `muted`) on a 20 dp line, then a 48 dp track. The handle carries the 3 to 1 edge, since a soft fill on the track does not |
| `OmniSegmented` | A `raised` track with an `outline` edge | No fill on the track, the `outline` edge kept, the selected segment in `accentSoft` |
| Automation card | A 191 by 220 dp card filled with the automation's colour, white text, the name in `heading` over up to three lines, a long summary | A row in a group: the 40 dp circle in the automation's colour, the name in `bodyStrong` that wraps, one summary line, and the switch or the run button in one 48 dp trailing slot. A problem line ("Off. Needs the home's location") is in `warn` with an icon |
| Rule editor block | A step-soft container with a step-colour edge | `card` with no edge. The step colour is on the block's label chip, its icon and the connector. The step-soft container shows only on the step being edited |
| `OmniSheet` | `sheet` #EBF1EF in light | White in light, unchanged in dark |
| `OmniButton`, `OmniChip`, `OmniChipRow`, `OmniEmptyState`, `OmniBanner` | | Unchanged in shape. They pick up the new surfaces and, in dark, the softer accent |

### By screen kind

| Screen kind | What changes | Why |
| --- | --- | --- |
| Dashboard (Home) | No hero card. The house switcher sits on the header row, the greeting is the 28 dp title, the status chips follow, then Favourites, Scenes and Rooms as 72 dp tiles. In the mock-up all three sections and the start of a room are above the fold, where today Favourites and one scene are | The first screen is about the house, and the frame around the greeting was the loudest thing on it |
| Device list (Devices) | Rows keep the plain collection by room (Decision 1) with bare glyphs, white surface in light, the status dot backed by its word as today | Already close to the apps compared. Only the icon box goes |
| Device page (a light) | Title in the bar, a flat hero with "On · 90%" at 32, sliders with labels above, Automations, Activity and More settings as one group. Everything fits above the fold, where today the third disclosure is cut by the navigation bar | The state leads, and the secondary blocks read as one set |
| TV page | Title in the bar and the remote keys on `card` with bare glyphs. The D-pad, keys and More buttons stay as built | The remote is already the page's middle band. The change is the header and the surfaces |
| Automation list | Rules and Scenes as groups of rows, a More group for helpers, saved values and ideas. Strong colour drops from 22 % to 3 % in light and from 24 % to 5 % in dark in the mock-up, and four automations show above the fold where two do today | The tab read as two posters. It now reads as a list of things that run |
| Rule editor | Neutral blocks, step colour as a mark, the same 12 dp between blocks | The colour coding stays, without filling a third of the screen |
| Add flow | Add-by-hand kinds stay a two-column grid, on white tiles in light. Forms keep the field components | Already structured. The surfaces carry it |
| Settings | Groups on white in light, bare glyphs, title at 28 / 500 | The page is already grouped. The box behind each icon was the noise |
| Make and Learn | The Up next card keeps its one primary Continue. Lesson tracks are rows with the lesson number in the leading circle | One strong action per screen stays the rule |

### What Omni Den keeps

These already read better than the apps compared, so the refinement leaves them alone.

- **The spacing rhythm.** One 4 dp grid with 32 above a section, 8 under its header and 12 between tiles. App B's editor puts 10, 24 and 78 dp between blocks on one screen (B-64).
- **Targets of 48 dp and text at 4.5 to 1 everywhere.** The apps' bar text buttons are about 64 by 36 dp, a day picker 46 by 28 dp (B-26, B-73), and app B puts grey text on its gradient (B-60).
- **State in words on every tile.** App A's tile shows a dash and ignores a tap with no reason (A-15 to A-17).
- **One labelled primary per screen.** App B greys its primary out with no reason (B-26).
- **A light's own colour on its tile.** It tells the colour at a glance, which neither app's tile does, and the hero now takes the same colour.
- **Five labelled tabs and Settings as a tab.**
- **Selected as the soft accent with a check**, the dark theme's tonal surfaces, the corner scale apart from tiles, and empty states with an icon, one line and one button and no illustration.

### Mock-ups

Drawn from the tokens and components above, in light and dark, beside today's captures. They are for judging the look before anything is built. Two rows on the Automations mock-up (Bedtime off, and a sunset rule that needs the home's location) were added to show the off and needs-fixing rows.

- Home: `~/scratch/visual-refine/mock/compare-home.png`
- A light's page: `~/scratch/visual-refine/mock/compare-light-page.png`
- Automations: `~/scratch/visual-refine/mock/compare-automations.png`

## Enforcement

### The token test

A new test, `test/design_tokens_test.dart`, reads every `.dart` file under `lib/ui/` outside `lib/ui/design/` with comments removed, and counts per file:

- `EdgeInsets`, `EdgeInsetsDirectional`, `SizedBox`, `BorderRadius`, `Radius.circular` and `size:` with a raw number other than 0;
- `fontSize:`, `fontWeight:` and `height:` inside a text style;
- `Color(`, `Color.fromARGB`, `Color.fromRGBO` and `Colors.*` other than `transparent`;
- raw `TextStyle(`, `OmniColors.`, `Scaffold(`, `AlertDialog(`, `showDialog`, `showModalBottomSheet`, `CircularProgressIndicator(` and `TextField(`;
- in a second phase, `SizedBox(height: OmniSpace.*)` and `EdgeInsets.*(OmniSpace.*)` between blocks, which become `OmniSection` and the gap roles.

The counts are checked against `test/design_tokens_allowlist.txt`, one `path: count` line per file, seeded with today's numbers. The test fails when a file not in the list has any hit, when a file's count goes above its line, and when a count goes below its line without the line being lowered. That last rule makes the list a ratchet: every batch lowers it, and it reaches zero for page chrome.

Drawing code is the one lasting exception. The simulator's part art, the breadboard and schematic painters, the plotter, the diagram painter and the workbench canvas draw real parts with real colours. Those colours move into canvas palette files under `lib/ui/design/canvas/` (starting from `simulator/sim_colors.dart`), and the painters stay on a separate, permanent allowlist for sizes only.

### The label and back test

`test/a11y_rules_test.dart` pumps the main screens with the test engine and reads every screen reader label on them. It fails when:

- a label contains "null", "undefined" or an empty slot (two separators with nothing between them, such as ", ,");
- a label carries a role word the screen reader adds itself ("Button", "Switch", "Double tap");
- two tappable cards or tiles on one screen share the same label;
- a drag handle has no label naming what it moves;
- a pushed page has no back arrow, or system Back does not leave it.

A source check beside it fails on a hand-written `Semantics` label or `tooltip` that ends in a role word.

### The component catalogue page

A Components tab joins Packets, Run log, Drivers and Engine on Settings, For developers, Developer (`settings/developer_page.dart`), opened by `ScreenLink(AppScreen.components)` at `/settings/developer/components`. It shows every component in the catalogue above, in every variant, twice side by side: once under the light theme and once under the dark one. Controls at the top switch the text size (100 %, 130 %, 200 %) and the width class. Each component lists the tokens it reads, so a token change can be checked by eye in one place.

The same page is the input to one golden test per theme, so a token change shows up as a single reviewed image diff before it reaches any screen.

## Migration plan

Each batch is one builder's work, lands as one commit per concern, and is proven the same way:

1. **Golden screenshots before and after.** A screenshot harness renders every screen in the batch with the test engine (`test/fake_engine.dart`, its fixtures, and the real fonts loaded the way `test/devices_b5/shots.dart` does) at 412 by 915 dp in light and dark, plus 900 and 1280 dp wide for list and detail pages. Batch 0 records the "before" set. Each later batch commits its "after" goldens, and the diff is reviewed screen by screen.
2. **The existing tests stay green.** 122 test files with 1,039 widget tests, including the template, disclosure, palette, light theme and usability tests. Keys tests rely on (`template-primary`, `step-primary`, `picker-search`, ...) stay.
3. **The token test's allowlist goes down** by the batch's files, to zero for those files where they are page chrome.
4. **A walk on the emulator** of every screen in the batch, light and dark, against the per-screen notes in the appendix.

### Batch 0: tokens, components and the harness

- `design/tokens.dart`: the gap, inset, icon, target and motion roles; `OmniWidth.large`; the 14 text roles with line heights, the old names kept as deprecated aliases; `outline` and the new dark `muted` in `OmniPalette`.
- `theme.dart`: `outline` for field, chip, outlined button and switch edges; the chip theme's selected colour to `accentSoft`.
- `design/`: `OmniSection`, `OmniListGroup`, `OmniTextField`, `OmniSearchField`, `OmniFormRow`, `OmniChipRow`, `OmniSwitchRow`, `OmniRemoteKey` and `OmniDPad`, `OmniProblem`, `OmniToolBar`, `templates/tool_page.dart`. Outside margins removed from `OmniCard`, `OmniHeroCard`, `OmniDisclosure`; templates place the gaps instead, with `margin` parameters kept until their last caller moves. The 2 dp start inset removed from `OmniSectionHeader` and `OmniListRow`. `subtitleLines` defaults to 2. Templates apply page margin and content width by width class. Skeletons match their rows. Selected styles follow the one rule.
- The Components tab and its two goldens, `test/design_tokens_test.dart` with the seeded allowlist, the screenshot harness and the "before" goldens.
- Because the templates now own the gaps, every screen moves a little in this batch. The "after" goldens of batch 0 are reviewed as one set, and anything that moved the wrong way is fixed in the template, not in a screen.

#### What batch 0 moved, template by template

The goldens are in `test/goldens/` (`dark/`, `light/`, `wide/` at 900 and 1280 dp, `components/`), drawn by `test/goldens/templates_golden_test.dart` and `components_golden_test.dart`. The "before" set was recorded on the tree before any token or component changed.

Every template now lays its blocks out in one flow (`OmniFlow` in `design/layout.dart`) that puts the gap roles between them and gives each block its own screen reader node. Cards, heroes, disclosures, banners and the segmented control carry no margin when a template or an `OmniSection` places them. A component a screen places by hand, inside its own column, keeps its old 12 dp margin until that screen moves in batches 1 to 4, so screens that build their own layout move less than template screens.

- `TabPage`, list mode (Settings). The body starts 8 dp under the title. Section headers sit 32 dp under the block above, and 8 dp over their first block from a 48 dp header row that keeps the same height with or without an action. Row text lost its 2 dp start inset and now shares the left edge of the headers. Subtitles take two lines. At 900 and 1280 dp the page is 720 dp wide and centred, with 32 dp margins, where it ran edge to edge before.
- `TabPage.custom` (Devices). The custom body lays out its own rows and headers, so its spacing holds. The 8 dp top gap, two-line subtitles ("not answering since 8 Nov 18:20" is no longer cut), the start inset, the divider that starts at the text, and the outline edge on the search field and the segmented track are what moved.
- `ListPage` (Rooms). The body starts 8 dp lower, the dividers start at the text, and the page is 720 dp and centred on the wider windows.
- `DetailPage` (a light). The hero sits 32 dp above the first control, where it was 24. "Actions" sits 32 dp under the slider, and the disclosures stay 12 dp apart. The page is 720 dp and centred on the wider windows.
- `DetailPage`, the generic device page. The remote is an `OmniDPad` with `OmniRemoteKey`s in place of seven outlined buttons named "up", "ok" and "back". The typed command is an `OmniTextField` with its label above it, and a reading is an `OmniListRow`. A device with power and a reading says the reading under its hero's "On".
- `DetailPage.custom` (the TV). The remote follows Decision 4: the D-pad with OK, Back, Home, Menu and Play or pause, then the volume and Mute. Power is the header's only. The second segmented control became a touchpad switch on the pad, and the channels, the input, the number pad, voice, the colour keys and the guide sit under More buttons, with typing and the app row under it, one row each.
- `FormPage` and `FormPage.instant` (adding a light, Appearance). Section headers take the 32 and 8 gaps. Field, ghost button and switch edges take the `outline` colour, so a control's boundary reads at 3:1 or more. The add form's fields are still placed by hand, so their 8 dp spacing waits for batch 3.
- `EditorPage` (the rule editor). The body starts 8 dp lower. The blocks are placed by the editor itself, so their spacing waits for batch 3.
- `StepFlow` (Set up your home). The step body starts 8 dp lower. The three button heights in the bar wait for batch 3.
- `SheetTemplate` and `showPickerSheet` (a room picker). The selected row takes the soft accent with its text 16 dp in, as every selected thing now does, and a sheet is 640 dp and centred on a window wider than a phone.

Three things moved the wrong way in the first "after" set and were fixed in the layout. A header under a screen's own group card read 48 dp below it, because the card still kept its 12 dp margin, so the flow now counts that margin toward the section gap (36 dp). A device page with no light controls showed 32 dp of empty space under the hero, so a block that draws nothing now takes no gap. The generic remote's keys touched the typed command under them, so the remote keeps 12 dp below its keys.

Button labels in the goldens read as words now where the before set drew boxes. A button's own text style named no typeface, and buttons now take the theme's, as every other text does. On the phone the face is the same.

Two type names keep their old size while their callers move, because the new role shares the name: `OmniText.body` stays 16 (a deprecated alias of `bodyLarge`), so the 14 role is `bodyMedium` until every caller reads `bodyLarge`, and `OmniText.mono` stays the 12 log face until logs read `monoSmall`. The other retired names are deprecated aliases of their roles.

The token allowlist started at 113 files and 490 raw values, and stands at 113 files and 480 after the three blocking fixes, the theme and the TV remote.

### Batch 1: list pages

- Tab roots Automations, Devices and Settings, and every `ListPage` user in the table above.
- Rows into `OmniListGroup` groups or collections, chip and search rows onto their components, section gaps onto `OmniSection`, two panes from expanded width.
- Proof as above, with the Devices and Settings two-pane goldens at 900 and 1280 dp.

### Batch 2: detail pages

- Every `DetailPage` user: devices of every kind, TV and remotes, board, tag, sensor, weather, speaker, LED strip, places, hub, lessons, samples, test runs.
- The hero stops repeating the title, `OmniProblem` replaces the three not-answering layouts, remotes move onto `OmniRemoteKey` and one `OmniDPad`, app badge and light preset colours move into tokens.

### Batch 3: forms, editors, flows and overlays

- `FormPage`, `FormPage.instant`, `EditorPage`, `StepFlow`, `SheetTemplate`, `PickerSheet` and `PromptSheet` users.
- Every `TextField` onto `OmniTextField`, `OmniSearchField` or `OmniFormRow`; `OmniSwitchRow` for instant settings; the action bar's equal heights and stacked layout; the editor's block spacing and connector; setup steps given content; sentence case in subtitles.

### Batch 4: dashboards and full-screen tools

- Home and Make on the dashboard shape with equal tile heights, the room tiles on the grid and the dashboard width.
- Workbench, simulator, terminal, run diagram and TV mirror on `ToolPage`, the two workbench dialogs as prompt sheets, canvas colours into `design/canvas/`, the shell hiding the navigation bar on tool pages.
- The allowlist ends at zero for page chrome. The second-phase gap check turns on.

Batches 1 to 4 touch disjoint files and can run side by side once batch 0 lands. The order above is by how many screens each fixes, most first.

### Before batch 0: the three fixes that block use

These do not wait for the tokens, because they are wrong whatever the tokens say:

1. Route every device kind to its own page in `devices/open_device.dart` (speaker, LED strip, IR remote, media server, weather), and give the TV mirror, cast, moving scenes and music sync an entry point. Proof: a widget test per kind that tapping its Devices row opens its page.
2. Replace the `dpad_remote`, `text_command` and `sensor` cases in `devices/capability_control.dart` with the remote key, text field and row components (built first in a minimal form inside `design/`), and give the generic hero a subtitle. Proof: a widget test that no button label on a device page equals a raw parameter value.
3. Start a prefilled automation draft clean in `automations/rule_editor.dart`. Proof: a widget test that back from an untouched prefilled editor pops with no dialog, and still asks after one edit.

## Decisions

1. **Settings-style pages group related rows in one card** [Approved]. Long lists of one kind (Devices, apps, packets, sheets) stay plain rows. Plain rows everywhere [Rejected]: denser, but long settings pages lose their grouping.
2. **A 32 dp gap between sections** [Approved], checked in the batch 0 goldens. 24 dp [Rejected]: it saves about one row on a long page but blurs where one group ends.
3. **Reading pages cap at 720 dp on wide screens** [Approved], so rows and paragraphs stay readable on a tablet in landscape. Full width with larger margins [Rejected].
4. **The TV remote shows what is pressed every time in front, and the full remote one tap down on the same page** [Approved]. In front: the D-pad with OK, Back, Home, Menu, Play and pause, Volume down, Mute and Volume up, with power in the header only. A "More buttons" section on the same page holds rewind and forward, channels, input, the number pad, voice, colours and guide. Typing and the app row sit below it, one row each. Fifteen keys in front [Rejected]: the page became longer than any other device page and buried the D-pad. Six keys with everything else on another screen [Rejected]: the full remote was asked for, so it stays on the page.
5. **Full-screen tools hide the navigation bar** [Approved]. The workbench, simulator, terminal and TV mirror get the whole height, with back to leave. Keeping the bar [Rejected]: the canvas is the job on these pages.
6. **How advanced choices are kept out of the way.**
   - A [Approved]. Each area keeps its own third layer (a thing's More settings, a Settings page), and For developers stays a closed disclosure in Settings. Nothing in the app changes with a mode. Every choice stays where its area puts it, so it is always found in the same place.
   - B [Rejected]. One "Show advanced options" switch in Settings that hides the third layer everywhere. The screens get shorter, but a person who needs one advanced choice once must first know the switch exists, and every page has two shapes to build and test.
   - C [Rejected]. A simple or full mode picked during setup. The same costs as B, plus a choice asked before the person knows the app.
7. **What Undo restores after a removal.** The engine keeps a removed automation and scene in Recently removed, so their Undo puts them back with their links. Rooms, pins, map areas and saved values have no such record.
   - A [Approved]. The engine keeps a removed record for every kind, as it does for automations, so Undo and Recently removed bring back the thing and what used it. This is engine work before the app can drop those confirmations.
   - B [Rejected]. The app keeps the removed item and creates it again on Undo. No engine change, but anything that pointed at the old item (an automation using a pin, devices in a room) is not restored.
   - C [Rejected]. Keep the confirmation for those four kinds and use Undo only for automations and scenes. Nothing to build, and removals keep two behaviours.
8. **What the widget and the system's device controls show.** Today they hold only scenes and automations, each picked for its slot.
   - A [Approved]. Home's Favourites by default, with "Choose for this widget" for an own list, and the scenes and automations on them as today. A person who stars a lamp on Home finds it on the widget and in the system's controls with nothing more to set, and a widget that needs a different set still gets one.
   - B [Rejected]. Every widget and control picks its own devices, as the run widgets do today. Nothing changes until someone sets each one, and the same list is chosen again on every surface.
   - C [Rejected]. A fixed set of the most used devices. Nothing to set, but the widget changes under the person's thumb as use changes, which breaks muscle memory.
9. **What Undo restores after a scene runs.** The engine runs a scene as a flow (`scene.run`) and keeps no record of the states before it.
   - A [Approved]. The engine records each device's state just before a scene changes it, and Undo, from the app, the CLI or a widget, puts back the devices the scene changed and that nothing has changed since. Engine work before the app can offer it.
   - B [Rejected]. The app reads the states before it asks the engine to run the scene and sends them back on Undo. No engine change, but a scene run from a widget, an automation or the CLI cannot be undone, and the app may read a state the engine has not polled yet.
   - C [Rejected]. No Undo. A person who wants the way back saves "how things are now" as a second scene first.
10. **The step library lists every kind and says why one is unavailable** [Approved]. A kind the home cannot use yet stays in its category, dimmed, and a tap says what it needs and where to set it up. Listing every kind teaches what Omni Den can do before the device that needs it is added, and the library keeps one shape in every home. Leaving out what cannot be used [Rejected]: the library is shorter, but a person with no sensors never learns that a device can start an automation, and the list changes from home to home.
11. **Scenes stay their own thing** [Approved]. A scene is saved from how things are now and run in one tap, and Undo puts back the states it changed (Decision 9). A rule with nothing in When has neither the capture nor the Undo. Scenes as automations with no trigger [Rejected]: it reads well where each new home starts with a few named ones that explain themselves, so the reason to keep scenes is the capture and the Undo, not that the other form confuses people.
12. **What leaving an edited automation does.**
    - A [Approved]. Back on an automation with changes asks once: Keep editing, Save as draft or Discard. A draft is saved off, marked Draft on its card, opens in the editor like any automation and never runs until it is saved for real. Back on an untouched one leaves with no question, a prefilled template included (top issue 3).
    - B [Rejected]. Discard or Keep editing only. The half-built rule is lost, or the person stays on a page they wanted to leave.
    - C [Rejected]. Save on leaving with no question. Nothing is lost, but a half-built rule is kept that nobody chose to keep, and an edit made by mistake replaces the working version.
13. **Single-choice pickers commit on the row tap** [Approved]. A sheet that picks one thing (a room, a mode, a step kind) closes as soon as a row is tapped, with the choice made. Sheets that pick several things, or that hold fields, keep their action bar. A Done button on every picker [Rejected]: one more tap on the most common sheet in the app, with nothing gained, since a wrong pick is undone by picking again.
14. **The dark theme's accent.** #00F5D4 is the Omni Den colour, and in dark it fills the primary button, the power button, Try again, Continue and the selected navigation icon, so it is the brightest thing on every dark screen (15 to 20 % of a light's page and Home in strong colour today).
    - A [Approved]. #5FD9C6 everywhere in dark, 11.2 to 1 on the background and 7.6 to 1 under `onAccent`. The colour reads as the same teal, and a filled button stops glowing. The light theme's #006A60 does not change.
    - B [Rejected]. #5FD9C6 for large fills (buttons, the power button, the switch track) and #00F5D4 kept for small marks (the favourite star, accent text, the focus ring). The brand colour stays visible, at the cost of two accents to keep apart in code and review.
    - C [Rejected]. Keep #00F5D4. The dark theme keeps its look, and the other rules still remove most of its uses.

## Appendix: audit evidence

Screenshots are in `~/scratch/ui-audit/`, taken on 2026-12-09 and 10 on a phone emulator at 412 dp wide (density 3), at 853 dp wide (density 1.5) for tablet, and from the desktop build. They show the emulator's own home data: two lamps that do not answer, a TV, a board, an NFC tag and the phone. Plugs, sensors and speakers were not present on the emulator, so their pages were read from source only.

| Screen | Screenshots | Notes beyond the top fifteen |
| --- | --- | --- |
| Home | `home-dark-top`, `home-dark-2` to `-4`, `home-light` to `-3`, `tablet-home-dark` | Header has four actions and no title, the house switcher sits in the hero. Section action text ends 16 dp inside the cards' right edge |
| Home sheets and search | `search-dark`, `help-sheet-dark`, `house-switcher-sheet-dark`, `mode-sheet-dark`, `sheet-home-sheets` | Search field leads with a chevron, suggestion chip is lowercase, help headings are plain bold text |
| Automations | `automations-dark`, `automations-dark-2`, `automations-light`, `tablet-automations-dark` | Scene run button is a 48 dp white circle beside a smaller switch on rule cards |
| Rule editor, step library, pickers | `editor-dark`, `editor-dark-2`, `editor-light`, `step-library-dark`, `step-library-dark-2`, `step-library-light`, `trigger-picker-dark`, `trigger-picker-dark-2`, `trigger-time-form-dark` | Step library rows have a divider after the last row. Picker rows run under the gesture bar |
| Devices | `devices-dark`, `devices-dark-2`, `devices-light`, `tablet-devices-dark` | Header has Help and Add but no search; the find field sits under the segmented control |
| Light page | `light-page-dark` to `-3`, `light-page-light`, `tablet-devices-light-page-dark` | |
| TV | `tv-dark` to `-3`, `tv-light`, `tv-apps-dark`, `tv-screen-dark` | Power sits in the header on the TV and in the hero on the light |
| Board, tag, phone | `board-dark`, `board-dark-2`, `board-light`, `tag-dark`, `phone-dark`, `phone-dark-2` | The phone's Torch and Do Not Disturb rows have switches whose subtitle says the state is unknown. "Run" text and chevrons mix as trailing items in one group |
| Add | `add-dark`, `add-dark-2`, `add-light`, `add-light-kinds-dark`, `add-bulb-form-dark` | Add-by-hand kinds are 108 dp tiles holding one word each. Discovery banner has more padding below its text than above |
| Make, samples, lessons, workbench | `make-dark` to `-3`, `make-light`, `samples-dark`, `samples-light`, `sample-detail-dark`, `sample-detail-dark-2`, `sample-detail-light`, `lesson-dark` to `-3`, `workbench-dark`, `workbench-canvas-dark`, `tablet-make-dark` | Every sample part has the same generic icon. The workbench stacks a tool bar, a run bar and the navigation bar, and truncates "Lesson: A button turns t..." |
| Settings | `settings-dark` to `-3`, `settings-light`, `settings-fordev-open-dark`, `tablet-settings-dark` | |
| Settings pages | `settings-rooms-dark`, `settings-places-dark`, `settings-home-location-dark`, `settings-appearance-dark`, `settings-phone-setup-dark`, `settings-security-dark`, `settings-alerts-dark`, `settings-backup-dark`, `settings-home-runs-on-dark`, `developer-dark`, `sheet-settings1`, `sheet-settings2` | Rooms rows have no icon box, so their text starts at a different edge from every other row. Places mixes a switch, "Set up", "Not yet" and a chevron as trailing items in one group. Appearance's colour dot is a circle where every other leading item is a rounded square |
| Set up your home | `onboarding-setup-dark`, `onboarding-setup-dark-2` | |
| Desktop | `desktop-home-empty-dark` | Discovery rows show raw addresses in front |
| New TV remote | `~/scratch/tv-shots/remote-dark.png`, `remote-light.png`, `touchpad-numbers-dark.png`, `not-paired-light.png`, `adb-only-pair-remote-light.png` (full-page renders), `sheet-tv-new` | See the TV remote rows of the findings |
| Workbench | `~/scratch/workbench-shots/d00` to `d21` (dark) and `e00` to `e27` (light), `sheet-wb1`, `sheet-wb2` | See the workbench rows of the findings |
| Contact sheets | `sheet-light-tabs`, `sheet-light-details`, `sheet-tablet`, `sheet-settings1`, `sheet-settings2`, `sheet-home-sheets` | Screens side by side, for review |

Contrast figures come from the palette values in `design/tokens.dart`, computed with the standard relative-luminance formula. Touch target sizes were not measured on the device in this audit; the components set 48 dp minimums in code, and the custom controls named above (time picker arrows, workbench tool chips, remote keys) move onto `OmniTarget` in their batches.
