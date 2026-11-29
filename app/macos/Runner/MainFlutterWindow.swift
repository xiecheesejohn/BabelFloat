import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var nativeBridge: Any?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    if #available(macOS 13.0, *) {
      let bridge = BabelMacNativeBridge(window: self)
      bridge.register(with: flutterViewController.engine.binaryMessenger)
      self.nativeBridge = bridge
    }

    super.awakeFromNib()
  }
}
