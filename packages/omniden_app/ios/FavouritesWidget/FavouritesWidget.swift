import AppIntents
import SwiftUI
import WidgetKit

// The Favourites widget and the system controls, on iOS and macOS. Both
// draw what the app last wrote to the app group: each favourite's state in
// words, on, off or sending, and a tap that switches it.

@main
struct FavouritesWidgetBundle: WidgetBundle {
  var body: some Widget {
    FavouritesWidget()
    if #available(iOS 18.0, macOS 26.0, *) {
      FavouriteControl1()
      FavouriteControl2()
      FavouriteControl3()
    }
  }
}

struct FavouritesEntry: TimelineEntry {
  let date: Date
  let tiles: [FavouriteTile]
  let sending: Set<String>
  /// False before the app has written anything: the widget says to open it.
  let written: Bool
}

@available(iOS 17.0, macOS 14.0, *)
struct FavouritesProvider: AppIntentTimelineProvider {
  func placeholder(in context: Context) -> FavouritesEntry {
    FavouritesEntry(
      date: Date(),
      tiles: [
        FavouriteTile(
          id: "desk_lamp", name: "Desk lamp", room: "Study", kind: "light", on: true,
          words: "On, 60%", canToggle: true),
        FavouriteTile(
          id: "kettle", name: "Kettle plug", room: "Kitchen", kind: "plug", on: false,
          words: "Off", canToggle: true),
      ],
      sending: [], written: true)
  }

  func snapshot(for configuration: FavouritesConfigIntent, in context: Context) async
    -> FavouritesEntry
  {
    entry(configuration)
  }

  func timeline(for configuration: FavouritesConfigIntent, in context: Context) async
    -> Timeline<FavouritesEntry>
  {
    // The app reloads the widget whenever it writes. The half hour only
    // catches a write the system did not pass on.
    Timeline(entries: [entry(configuration)], policy: .after(Date().addingTimeInterval(30 * 60)))
  }

  private func entry(_ configuration: FavouritesConfigIntent) -> FavouritesEntry {
    let store = FavouritesStore()
    let snapshot = store?.read()
    return FavouritesEntry(
      date: Date(),
      tiles: snapshot?.tiles(chosen: configuration.chosenIds) ?? [],
      sending: store?.sending() ?? [],
      written: snapshot != nil)
  }
}

@available(iOS 17.0, macOS 14.0, *)
struct FavouritesWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: "favourites", intent: FavouritesConfigIntent.self, provider: FavouritesProvider()
    ) { entry in
      FavouritesView(entry: entry)
        .containerBackground(.fill.tertiary, for: .widget)
    }
    .configurationDisplayName("Favourites")
    .description("Home's Favourites with their state. Tap one to switch it.")
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
  }
}

/// The house accent, on and selected, in both themes.
private func accent(_ scheme: ColorScheme) -> Color {
  scheme == .dark
    ? Color(red: 0, green: 0.961, blue: 0.831)
    : Color(red: 0, green: 0.416, blue: 0.376)
}

func symbol(for tile: FavouriteTile) -> String {
  switch tile.kind {
  case "light": return "lightbulb.fill"
  case "plug": return "powerplug.fill"
  case "lock": return tile.on == true ? "lock.open.fill" : "lock.fill"
  case "media": return "tv.fill"
  case "sensor": return "thermometer.medium"
  case "computer": return "desktopcomputer"
  case "board": return "cpu"
  case "switch": return "switch.2"
  default: return "house.fill"
  }
}

@available(iOS 17.0, macOS 14.0, *)
struct FavouritesView: View {
  let entry: FavouritesEntry
  @Environment(\.widgetFamily) private var family
  @Environment(\.colorScheme) private var scheme

  private var capacity: Int {
    switch family {
    case .systemSmall: return 2
    case .systemMedium: return 4
    default: return 8
    }
  }

  var body: some View {
    if !entry.written {
      empty("Open Omni Den once to show your favourites here.")
    } else if entry.tiles.isEmpty {
      empty("Star a device on Home to show it here.")
    } else {
      let shown = Array(entry.tiles.prefix(capacity))
      let columns = family == .systemMedium ? 2 : 1
      LazyVGrid(
        columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns),
        spacing: 6
      ) {
        ForEach(shown) { tile in row(tile) }
      }
    }
  }

  private func empty(_ text: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text("Favourites").font(.headline)
      Text(text).font(.caption).foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  @ViewBuilder private func row(_ tile: FavouriteTile) -> some View {
    let look = TileWords.look(tile, sending: entry.sending)
    let content = HStack(spacing: 8) {
      Image(systemName: symbol(for: tile))
        .font(.body)
        .foregroundStyle(look == .on ? accent(scheme) : .secondary)
        .frame(width: 24)
      VStack(alignment: .leading, spacing: 0) {
        Text(tile.name).font(.subheadline.weight(.semibold)).lineLimit(1)
        Text(TileWords.line(tile, sending: entry.sending))
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 8)
    .padding(.vertical, 6)
    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    .background(
      RoundedRectangle(cornerRadius: 12)
        .fill(look == .on ? accent(scheme).opacity(0.18) : Color.primary.opacity(0.06))
    )
    .opacity(look == .unavailable ? 0.6 : 1)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(TileWords.accessibilityLabel(tile, sending: entry.sending))
    .accessibilityHint(TileWords.accessibilityHint(tile))

    if tile.canToggle && look != .sending {
      if tile.needsUnlock {
        Button(intent: UnlockToggleFavouriteIntent(id: tile.id, on: TileWords.next(tile))) {
          content
        }
        .buttonStyle(.plain)
      } else {
        Button(intent: ToggleFavouriteIntent(id: tile.id, on: TileWords.next(tile))) {
          content
        }
        .buttonStyle(.plain)
      }
    } else {
      // Nothing to switch now: a tap opens its page.
      Link(destination: deviceLink(tile)) { content }
    }
  }
}

func deviceLink(_ tile: FavouriteTile) -> URL {
  let id = tile.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? tile.id
  return URL(string: "omniden://open/device/\(id)") ?? URL(string: "omniden://open/home")!
}

// The system controls: one per favourite slot, in Home's order, so a
// person adds "Favourite 1" and it follows whatever is first on Home.

@available(iOS 18.0, macOS 26.0, *)
struct FavouriteSlotValue {
  let name: String
  let on: Bool
  let words: String
  let symbol: String
}

@available(iOS 18.0, macOS 26.0, *)
struct FavouriteSlotProvider: ControlValueProvider {
  let slot: Int

  var previewValue: FavouriteSlotValue {
    FavouriteSlotValue(name: "Favourite \(slot + 1)", on: false, words: "Off", symbol: "house.fill")
  }

  func currentValue() async throws -> FavouriteSlotValue {
    let store = FavouritesStore()
    guard let tile = store?.read()?.tile(slot: slot) else {
      return FavouriteSlotValue(
        name: "Favourite \(slot + 1)", on: false, words: "Star a device on Home",
        symbol: "star")
    }
    return FavouriteSlotValue(
      name: tile.name, on: tile.on == true,
      words: TileWords.line(tile, sending: store?.sending() ?? []), symbol: symbol(for: tile))
  }
}

@available(iOS 18.0, macOS 26.0, *)
private func slotControl(_ slot: Int) -> some ControlWidgetConfiguration {
  StaticControlConfiguration(
    kind: "favourite-slot-\(slot + 1)", provider: FavouriteSlotProvider(slot: slot)
  ) { value in
    ControlWidgetToggle(value.name, isOn: value.on, action: SetFavouriteSlotIntent(slot: slot)) {
      isOn in
      Label(value.words, systemImage: value.symbol)
    }
  }
  .displayName("Favourite \(slot + 1)")
  .description("Switches the device in this place among Home's Favourites.")
}

@available(iOS 18.0, macOS 26.0, *)
struct FavouriteControl1: ControlWidget {
  var body: some ControlWidgetConfiguration { slotControl(0) }
}

@available(iOS 18.0, macOS 26.0, *)
struct FavouriteControl2: ControlWidget {
  var body: some ControlWidgetConfiguration { slotControl(1) }
}

@available(iOS 18.0, macOS 26.0, *)
struct FavouriteControl3: ControlWidget {
  var body: some ControlWidgetConfiguration { slotControl(2) }
}
