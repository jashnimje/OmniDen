import XCTest

@testable import FavouritesKit

final class FavouritesKitTests: XCTestCase {
  private func store() -> FavouritesStore {
    let name = "favourites-test-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return FavouritesStore(defaults: defaults)
  }

  private let lamp: [String: Any] = [
    "id": "desk_lamp", "name": "Desk lamp", "room": "Study", "kind": "light",
    "online": true, "on": true, "words": "On, 60%", "canToggle": true, "needsUnlock": false,
  ]
  private let door: [String: Any] = [
    "id": "front_door", "name": "Front door", "kind": "lock", "online": true,
    "on": false, "words": "Off", "canToggle": true, "needsUnlock": true,
  ]

  func testReadsWhatTheAppWrites() {
    let snapshot = FavouritesSnapshot.from(channelArguments: [
      "favourites": [lamp, door, ["no": "id"]],
      "all": [lamp, door, ["id": "hall_lamp", "name": "Hall lamp", "online": false]],
      "at": "2026-12-15T10:00:00Z",
    ])!
    XCTAssertEqual(snapshot.favourites.map(\.id), ["desk_lamp", "front_door"])
    XCTAssertEqual(snapshot.all.count, 3)
    XCTAssertTrue(snapshot.favourites[1].needsUnlock)
    let hall = snapshot.all[2]
    XCTAssertFalse(hall.canToggle, "a missing field reads as nothing to switch")
    XCTAssertNil(hall.on)

    let s = store()
    s.write(snapshot)
    XCTAssertEqual(s.read(), snapshot)
  }

  func testFollowsHomeUnlessGivenItsOwnList() {
    let snapshot = FavouritesSnapshot.from(channelArguments: [
      "favourites": [lamp], "all": [lamp, door],
    ])!
    XCTAssertEqual(snapshot.tiles(chosen: nil).map(\.id), ["desk_lamp"])
    XCTAssertEqual(snapshot.tiles(chosen: []).map(\.id), ["desk_lamp"])
    XCTAssertEqual(
      snapshot.tiles(chosen: ["front_door", "gone", "desk_lamp"]).map(\.id),
      ["front_door", "desk_lamp"])
    XCTAssertEqual(snapshot.tile(slot: 0)?.id, "desk_lamp")
    XCTAssertNil(snapshot.tile(slot: 1))
  }

  func testQueueKeepsTheLastTapPerFavourite() {
    let s = store()
    s.enqueue(PendingToggle(id: "desk_lamp", on: false, authenticated: false))
    s.enqueue(PendingToggle(id: "front_door", on: true, authenticated: true))
    s.enqueue(PendingToggle(id: "desk_lamp", on: true, authenticated: false))
    XCTAssertEqual(s.sending(), ["desk_lamp", "front_door"])
    let taken = s.takePending()
    XCTAssertEqual(taken.map(\.id), ["front_door", "desk_lamp"])
    XCTAssertEqual(taken[1].on, true)
    XCTAssertEqual(taken[0].channelValue["authenticated"] as? Bool, true)
    XCTAssertEqual(taken[1].channelValue["authenticated"] as? Bool, false)
    XCTAssertTrue(s.takePending().isEmpty)
    XCTAssertTrue(s.sending().isEmpty)
  }

  func testQueueIsCapped() {
    let s = store()
    for i in 0..<(FavouritesShared.maxPending + 5) {
      s.enqueue(PendingToggle(id: "d\(i)", on: true, authenticated: false))
    }
    let taken = s.takePending()
    XCTAssertEqual(taken.count, FavouritesShared.maxPending)
    XCTAssertEqual(taken.first?.id, "d5")
  }

  func testWordsAndLooks() {
    let snapshot = FavouritesSnapshot.from(channelArguments: [
      "favourites": [lamp, door, ["id": "hall_lamp", "name": "Hall lamp", "online": false]],
    ])!
    let (l, d, h) = (snapshot.favourites[0], snapshot.favourites[1], snapshot.favourites[2])
    XCTAssertEqual(TileWords.look(l, sending: []), .on)
    XCTAssertEqual(TileWords.look(d, sending: []), .off)
    XCTAssertEqual(TileWords.look(h, sending: []), .unavailable)
    XCTAssertEqual(TileWords.look(l, sending: ["desk_lamp"]), .sending)
    XCTAssertEqual(TileWords.line(l, sending: ["desk_lamp"]), "Sending")
    XCTAssertEqual(TileWords.line(h, sending: []), "Not answering")
    XCTAssertFalse(TileWords.next(l))
    XCTAssertTrue(TileWords.next(d))
    XCTAssertEqual(TileWords.accessibilityHint(d), "Unlock to turn on")
    XCTAssertEqual(TileWords.accessibilityHint(h), "Opens Omni Den")
  }

  func testLabelsHaveNoEmptySlotsOrRoleWords() {
    let snapshot = FavouritesSnapshot.from(channelArguments: [
      "favourites": [lamp, door, ["id": "x", "name": "Plug", "room": "", "online": true]],
    ])!
    for tile in snapshot.favourites {
      let label = TileWords.accessibilityLabel(tile, sending: [])
      XCTAssertFalse(label.contains("null"), label)
      XCTAssertFalse(label.contains(", ,"), label)
      XCTAssertFalse(label.hasSuffix(", "), label)
      XCTAssertFalse(label.lowercased().contains("button"), label)
    }
    XCTAssertEqual(
      TileWords.accessibilityLabel(snapshot.favourites[0], sending: []), "Desk lamp, Study, On, 60%")
    XCTAssertEqual(
      TileWords.accessibilityLabel(snapshot.favourites[2], sending: []), "Plug, Not read yet")
  }
}
