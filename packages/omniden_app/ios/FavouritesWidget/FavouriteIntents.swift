import AppIntents
import Foundation
import WidgetKit

// The intents a Favourites widget or control runs. Each only queues the
// toggle in the app group and opens the app, because the engine runs
// inside the app. This file is in the widget extension and in the app, so
// the system can run an intent in either.

/// The name of the cross-process note an intent posts once it has queued a
/// toggle, so an app that is already open sends it at once.
let favouritesPendingNote = "com.jashnm.omnidenApp.favourites.pending"

@available(iOS 17.0, macOS 14.0, *)
func queueFavouriteToggle(id: String, on: Bool, authenticated: Bool) {
  guard let store = FavouritesStore() else { return }
  store.enqueue(PendingToggle(id: id, on: on, authenticated: authenticated))
  CFNotificationCenterPostNotification(
    CFNotificationCenterGetDarwinNotifyCenter(),
    CFNotificationName(favouritesPendingNote as CFString), nil, nil, true)
  reloadFavouriteSurfaces()
}

/// Redraws every Favourites widget and system control.
func reloadFavouriteSurfaces() {
  WidgetCenter.shared.reloadAllTimelines()
  if #available(iOS 18.0, macOS 26.0, *) {
    ControlCenter.shared.reloadAllControls()
  }
}

/// Switches one favourite that is not a lock or a door.
@available(iOS 17.0, macOS 14.0, *)
struct ToggleFavouriteIntent: AppIntent {
  static var title: LocalizedStringResource = "Switch a favourite"
  static var openAppWhenRun: Bool = true
  static var isDiscoverable: Bool = false

  @Parameter(title: "Device") var id: String
  @Parameter(title: "On") var on: Bool

  init() {}

  init(id: String, on: Bool) {
    self.id = id
    self.on = on
  }

  func perform() async throws -> some IntentResult {
    queueFavouriteToggle(id: id, on: on, authenticated: false)
    return .result()
  }
}

/// Switches a lock or a door. The system asks for the phone's unlock
/// before it runs, so its request is the only one sent as unlocked.
@available(iOS 17.0, macOS 14.0, *)
struct UnlockToggleFavouriteIntent: AppIntent {
  static var title: LocalizedStringResource = "Switch a lock or a door"
  static var openAppWhenRun: Bool = true
  static var isDiscoverable: Bool = false
  static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

  @Parameter(title: "Device") var id: String
  @Parameter(title: "On") var on: Bool

  init() {}

  init(id: String, on: Bool) {
    self.id = id
    self.on = on
  }

  func perform() async throws -> some IntentResult {
    queueFavouriteToggle(id: id, on: on, authenticated: true)
    return .result()
  }
}

/// What a widget shows: Home's Favourites, or its own list.
@available(iOS 17.0, macOS 14.0, *)
enum FavouritesSource: String, AppEnum {
  case home
  case chosen

  static var typeDisplayRepresentation: TypeDisplayRepresentation = "Show"
  static var caseDisplayRepresentations: [FavouritesSource: DisplayRepresentation] = [
    .home: "Follow Home's Favourites",
    .chosen: "Choose for this widget",
  ]
}

/// A device a widget can be given, from what the app last wrote.
@available(iOS 17.0, macOS 14.0, *)
struct FavouriteEntity: AppEntity {
  static var typeDisplayRepresentation: TypeDisplayRepresentation = "Device"
  static var defaultQuery = FavouriteQuery()

  let id: String
  let name: String
  let room: String?

  var displayRepresentation: DisplayRepresentation {
    if let room = room, !room.isEmpty {
      return DisplayRepresentation(title: "\(name)", subtitle: "\(room)")
    }
    return DisplayRepresentation(title: "\(name)")
  }

  init(_ tile: FavouriteTile) {
    id = tile.id
    name = tile.name
    room = tile.room
  }
}

@available(iOS 17.0, macOS 14.0, *)
struct FavouriteQuery: EntityQuery {
  private func every() -> [FavouriteEntity] {
    let snapshot = FavouritesStore()?.read()
    let tiles = (snapshot?.all.isEmpty == false ? snapshot?.all : snapshot?.favourites) ?? []
    return tiles.map(FavouriteEntity.init)
  }

  func entities(for identifiers: [String]) async throws -> [FavouriteEntity] {
    let byId = Dictionary(every().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    return identifiers.compactMap { byId[$0] }
  }

  func suggestedEntities() async throws -> [FavouriteEntity] { every() }
}

/// The widget's settings: follow Home's Favourites by default, or a list
/// of its own.
@available(iOS 17.0, macOS 14.0, *)
struct FavouritesConfigIntent: WidgetConfigurationIntent {
  static var title: LocalizedStringResource = "Favourites"
  static var description = IntentDescription(
    "Shows Home's Favourites, or the devices you choose for this widget.")

  @Parameter(title: "Show", default: .home) var source: FavouritesSource
  @Parameter(title: "Devices") var devices: [FavouriteEntity]?

  static var parameterSummary: some ParameterSummary {
    When(\.$source, .equalTo, FavouritesSource.chosen) {
      Summary("Show \(\.$source)") { \.$devices }
    } otherwise: {
      Summary("Show \(\.$source)")
    }
  }

  /// The ids to draw, or nil to follow Home.
  var chosenIds: [String]? {
    source == .chosen ? devices?.map(\.id) : nil
  }
}

/// Switches the favourite in a system control's slot. A control can hold
/// a lock as well as a lamp, so every control asks for the unlock first.
@available(iOS 18.0, macOS 26.0, *)
struct SetFavouriteSlotIntent: SetValueIntent {
  static var title: LocalizedStringResource = "Switch a favourite"
  static var openAppWhenRun: Bool = true
  static var isDiscoverable: Bool = false
  static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

  @Parameter(title: "Slot") var slot: Int
  @Parameter(title: "On") var value: Bool

  init() {}

  init(slot: Int) { self.slot = slot }

  func perform() async throws -> some IntentResult {
    if let tile = FavouritesStore()?.read()?.tile(slot: slot), tile.canToggle {
      queueFavouriteToggle(id: tile.id, on: value, authenticated: true)
    }
    return .result()
  }
}
