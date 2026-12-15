import Foundation

/// Where the app and its widgets meet: one app group's defaults. The app
/// writes the snapshot of Home's Favourites, and a widget queues the
/// toggles a tap asks for, which the app sends to the engine when it opens.
public enum FavouritesShared {
  /// The app group both the app and the widget extension are entitled to.
  public static let appGroup = "group.com.jashnm.omnidenApp"
  static let snapshotKey = "favourites.snapshot"
  static let pendingKey = "favourites.pending"

  /// The most toggles kept waiting. Older ones drop first.
  public static let maxPending = 50
}

/// One favourite as the engine's `favourite.tiles` gives it.
public struct FavouriteTile: Codable, Equatable, Hashable, Identifiable {
  public let id: String
  public let name: String
  public let room: String?
  public let kind: String
  public let icon: String?
  public let online: Bool
  public let on: Bool?
  public let words: String
  public let canToggle: Bool
  public let needsUnlock: Bool

  public init(
    id: String, name: String, room: String? = nil, kind: String = "device",
    icon: String? = nil, online: Bool = true, on: Bool? = nil, words: String = "",
    canToggle: Bool = false, needsUnlock: Bool = false
  ) {
    self.id = id
    self.name = name
    self.room = room
    self.kind = kind
    self.icon = icon
    self.online = online
    self.on = on
    self.words = words
    self.canToggle = canToggle
    self.needsUnlock = needsUnlock
  }

  enum CodingKeys: String, CodingKey {
    case id, name, room, kind, icon, online, on, words, canToggle, needsUnlock
  }

  /// Anything missing reads as the safe value: not answering, nothing to
  /// switch, and a lock until said otherwise is never assumed.
  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    name = (try? c.decode(String.self, forKey: .name)) ?? id
    room = try? c.decode(String.self, forKey: .room)
    kind = (try? c.decode(String.self, forKey: .kind)) ?? "device"
    icon = try? c.decode(String.self, forKey: .icon)
    online = (try? c.decode(Bool.self, forKey: .online)) ?? false
    on = try? c.decode(Bool.self, forKey: .on)
    words = (try? c.decode(String.self, forKey: .words)) ?? ""
    canToggle = (try? c.decode(Bool.self, forKey: .canToggle)) ?? false
    needsUnlock = (try? c.decode(Bool.self, forKey: .needsUnlock)) ?? false
  }
}

/// What the app last wrote: Home's Favourites in Home's order, and every
/// device as a tile for a widget given its own list.
public struct FavouritesSnapshot: Codable, Equatable {
  public var favourites: [FavouriteTile]
  public var all: [FavouriteTile]
  public var at: String?

  public init(favourites: [FavouriteTile], all: [FavouriteTile] = [], at: String? = nil) {
    self.favourites = favourites
    self.all = all
    self.at = at
  }

  /// The snapshot from its stored bytes, or nil when they do not read.
  public static func decode(_ data: Data) -> FavouritesSnapshot? {
    try? JSONDecoder().decode(FavouritesSnapshot.self, from: data)
  }

  /// The snapshot from what the app's `setFavourites` call carries. A tile
  /// that does not read is left out rather than failing the rest.
  public static func from(channelArguments: Any?) -> FavouritesSnapshot? {
    guard let map = channelArguments as? [String: Any] else { return nil }
    func tiles(_ key: String) -> [FavouriteTile] {
      guard let list = map[key] as? [Any] else { return [] }
      return list.compactMap { item in
        guard JSONSerialization.isValidJSONObject(item),
          let data = try? JSONSerialization.data(withJSONObject: item)
        else { return nil }
        return try? JSONDecoder().decode(FavouriteTile.self, from: data)
      }
    }
    return FavouritesSnapshot(
      favourites: tiles("favourites"), all: tiles("all"), at: map["at"] as? String)
  }

  public func encoded() -> Data? { try? JSONEncoder().encode(self) }

  /// The tiles a widget draws: Home's Favourites when it follows Home
  /// (no list, or an empty one), else its own list in its own order, from
  /// every device the app wrote.
  public func tiles(chosen: [String]?) -> [FavouriteTile] {
    guard let chosen = chosen, !chosen.isEmpty else { return favourites }
    let byId = Dictionary((all + favourites).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    return chosen.compactMap { byId[$0] }
  }

  /// The favourite in a system control's slot, counted from 0 in Home's
  /// order, or nil when there are fewer favourites.
  public func tile(slot: Int) -> FavouriteTile? {
    slot >= 0 && slot < favourites.count ? favourites[slot] : nil
  }
}

/// A toggle a widget or a control asked for, waiting for the app.
/// `authenticated` is set only by the intent the system ran behind the
/// phone's unlock, so only that one may open a lock or a door.
public struct PendingToggle: Codable, Equatable {
  public let id: String
  public let on: Bool?
  public let authenticated: Bool
  public let at: Date

  public init(id: String, on: Bool?, authenticated: Bool, at: Date = Date()) {
    self.id = id
    self.on = on
    self.authenticated = authenticated
    self.at = at
  }

  /// As the app's `takePending` returns it to Dart.
  public var channelValue: [String: Any] {
    var out: [String: Any] = ["id": id, "authenticated": authenticated]
    if let on = on { out["on"] = on }
    return out
  }
}

/// How a tile draws.
public enum TileLook: Equatable {
  case on, off, sending, unavailable
}

public enum TileWords {
  /// What the tile looks like now. A tile with a toggle waiting is
  /// sending until the app has sent it and written the new state.
  public static func look(_ tile: FavouriteTile, sending: Set<String>) -> TileLook {
    if sending.contains(tile.id) { return .sending }
    if !tile.online { return .unavailable }
    switch tile.on {
    case .some(true): return .on
    case .some(false): return .off
    case .none: return tile.canToggle ? .off : .unavailable
    }
  }

  /// The line under the name: "Sending" while a toggle waits, else the
  /// engine's words ("On, 60%", "Not answering").
  public static func line(_ tile: FavouriteTile, sending: Set<String>) -> String {
    if sending.contains(tile.id) { return "Sending" }
    return tile.words.isEmpty ? (tile.online ? "Not read yet" : "Not answering") : tile.words
  }

  /// What a tap switches to: the other way from now, on when not known.
  public static func next(_ tile: FavouriteTile) -> Bool { !(tile.on ?? false) }

  /// What a screen reader says: the name, the room, the state and what a
  /// tap does, with no empty slots and no role words.
  public static func accessibilityLabel(_ tile: FavouriteTile, sending: Set<String>) -> String {
    var parts = [tile.name]
    if let room = tile.room, !room.isEmpty { parts.append(room) }
    parts.append(line(tile, sending: sending))
    return parts.joined(separator: ", ")
  }

  public static func accessibilityHint(_ tile: FavouriteTile) -> String {
    guard tile.canToggle else { return "Opens Omni Den" }
    let action = next(tile) ? "turn on" : "turn off"
    return tile.needsUnlock ? "Unlock to \(action)" : "Tap to \(action)"
  }
}

/// The app group's store, read by the widgets and written by the app.
public final class FavouritesStore {
  private let defaults: UserDefaults

  public init(defaults: UserDefaults) { self.defaults = defaults }

  /// The shared store, or nil when the app group is not entitled (a build
  /// signed without it).
  public convenience init?(suiteName: String = FavouritesShared.appGroup) {
    guard
      FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: suiteName) != nil,
      let defaults = UserDefaults(suiteName: suiteName)
    else { return nil }
    self.init(defaults: defaults)
  }

  public func write(_ snapshot: FavouritesSnapshot) {
    guard let data = snapshot.encoded() else { return }
    defaults.set(data, forKey: FavouritesShared.snapshotKey)
  }

  public func read() -> FavouritesSnapshot? {
    guard let data = defaults.data(forKey: FavouritesShared.snapshotKey) else { return nil }
    return FavouritesSnapshot.decode(data)
  }

  /// Every toggle waiting, oldest first.
  public func pending() -> [PendingToggle] {
    guard let data = defaults.data(forKey: FavouritesShared.pendingKey),
      let list = try? JSONDecoder().decode([PendingToggle].self, from: data)
    else { return [] }
    return list
  }

  /// Queues [toggle]. A newer tap on the same favourite replaces the older
  /// one, so a double tap sends what the person meant last.
  public func enqueue(_ toggle: PendingToggle) {
    var list = pending().filter { $0.id != toggle.id }
    list.append(toggle)
    if list.count > FavouritesShared.maxPending {
      list.removeFirst(list.count - FavouritesShared.maxPending)
    }
    save(list)
  }

  /// The ids with a toggle waiting, which draw as sending.
  public func sending() -> Set<String> { Set(pending().map(\.id)) }

  /// Hands every waiting toggle to the app and empties the queue.
  public func takePending() -> [PendingToggle] {
    let list = pending()
    save([])
    return list
  }

  private func save(_ list: [PendingToggle]) {
    if list.isEmpty {
      defaults.removeObject(forKey: FavouritesShared.pendingKey)
    } else if let data = try? JSONEncoder().encode(list) {
      defaults.set(data, forKey: FavouritesShared.pendingKey)
    }
  }
}
