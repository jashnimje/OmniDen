import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  /// The Favourites widgets' channel, kept for the window's life.
  private var favourites: FavouritesBridge?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    favourites = FavouritesBridge(messenger: flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}
