import Foundation

#if os(iOS)
  import Flutter
#else
  import FlutterMacOS
#endif

/// The app's side of the Favourites widgets, on the omniden/apple_widgets
/// channel (`apple_widgets.dart`): `setFavourites` writes what the widgets
/// draw into the app group and redraws them, `takePending` hands Dart the
/// toggles the widgets queued, and `pendingChanged` tells Dart a widget
/// just queued one while the app is open. Compiled into the app only.
final class FavouritesBridge {
  static let channelName = "omniden/apple_widgets"

  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: Self.channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "setFavourites":
        guard let snapshot = FavouritesSnapshot.from(channelArguments: call.arguments) else {
          result(FlutterError(code: "invalid", message: "favourites must be a map", details: nil))
          return
        }
        guard let store = FavouritesStore() else {
          result(
            FlutterError(
              code: "no_app_group", message: "This build has no shared store for widgets",
              details: nil))
          return
        }
        store.write(snapshot)
        reloadFavouriteSurfaces()
        result(true)
      case "takePending":
        result(FavouritesStore()?.takePending().map(\.channelValue) ?? [])
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    CFNotificationCenterAddObserver(
      CFNotificationCenterGetDarwinNotifyCenter(),
      Unmanaged.passUnretained(self).toOpaque(),
      { _, observer, _, _, _ in
        guard let observer = observer else { return }
        let bridge = Unmanaged<FavouritesBridge>.fromOpaque(observer).takeUnretainedValue()
        DispatchQueue.main.async { bridge.channel.invokeMethod("pendingChanged", arguments: nil) }
      },
      favouritesPendingNote as CFString, nil, .deliverImmediately)
  }

  deinit {
    CFNotificationCenterRemoveEveryObserver(
      CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque())
  }
}
