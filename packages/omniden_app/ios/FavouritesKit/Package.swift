// swift-tools-version:5.9
// The Favourites widgets' shared logic: reading the snapshot the app
// writes, the words and states a tile draws, and the queue of toggles a
// widget hands back to the app. The iOS and macOS widget extensions and
// both Runners compile Sources/FavouritesKit directly; this package is how
// it is tested with `swift test` on a Mac, with no signing.
import PackageDescription

let package = Package(
  name: "FavouritesKit",
  platforms: [.iOS(.v15), .macOS(.v12)],
  products: [.library(name: "FavouritesKit", targets: ["FavouritesKit"])],
  targets: [
    .target(name: "FavouritesKit"),
    .testTarget(name: "FavouritesKitTests", dependencies: ["FavouritesKit"]),
  ]
)
