import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    self.title = "WorshipLyrics"
    self.titlebarAppearsTransparent = false

    // Comfortable default desktop size, centered on the main screen.
    let targetSize = NSSize(width: 1440, height: 900)
    var frame = self.frame
    if let screen = NSScreen.main {
      let visible = screen.visibleFrame
      let x = visible.midX - targetSize.width / 2
      let y = visible.midY - targetSize.height / 2
      frame = NSRect(x: x, y: y, width: targetSize.width, height: targetSize.height)
    } else {
      frame.size = targetSize
    }
    self.setFrame(frame, display: true)
    self.minSize = NSSize(width: 900, height: 600)

    RegisterGeneratedPlugins(registry: flutterViewController)

    // Wire native channels (audience/external-display management) now that
    // the FlutterViewController exists.
    (NSApp.delegate as? AppDelegate)?.registerChannels(for: flutterViewController)
    (NSApp.delegate as? AppDelegate)?.setMainWindow(self)

    super.awakeFromNib()
  }
}
