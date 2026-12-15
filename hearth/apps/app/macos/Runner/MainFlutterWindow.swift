import Cocoa
import FlutterMacOS

// The macOS window (M4 spec §3.2): the native title bar stays, transparent over a full-size content view, with the
// traffic lights at (12, 10). The app draws only a drag strip under them; `cindrly/window` gives it startDrag and
// zoom, and sends state events (focused, maximized/zoomed, fullscreen) like the Windows and Linux runners.
class MainFlutterWindow: NSWindow {
  private var channel: FlutterMethodChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    titlebarAppearsTransparent = true
    titleVisibility = .hidden
    styleMask.insert(.fullSizeContentView)
    minSize = NSSize(width: 900, height: 580)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let ch = FlutterMethodChannel(
      name: "cindrly/window", binaryMessenger: flutterViewController.engine.binaryMessenger)
    ch.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return result(nil) }
      switch call.method {
      case "minimize": self.miniaturize(nil)
      case "toggleMaximize": self.zoom(nil)
      case "close": self.performClose(nil)
      case "startDrag":
        if let e = NSApp.currentEvent { self.performDrag(with: e) }
      case "systemTitleBar": return result(false)
      case "setSystemTitleBar": break
      default: return result(FlutterMethodNotImplemented)
      }
      result(nil)
    }
    channel = ch

    let nc = NotificationCenter.default
    for name in [
      NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
      NSWindow.didResizeNotification, NSWindow.didEnterFullScreenNotification,
      NSWindow.didExitFullScreenNotification,
    ] {
      nc.addObserver(forName: name, object: self, queue: .main) { [weak self] _ in
        self?.placeTrafficLights()
        self?.sendState()
      }
    }
    super.awakeFromNib()
    placeTrafficLights()
  }

  private func placeTrafficLights() {
    guard !styleMask.contains(.fullScreen) else { return }
    let buttons: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
    var x: CGFloat = 12
    for type in buttons {
      guard let b = standardWindowButton(type), let bar = b.superview else { continue }
      b.setFrameOrigin(NSPoint(x: x, y: bar.frame.height - b.frame.height - 10))
      x += b.frame.width + 6
    }
  }

  private func sendState() {
    channel?.invokeMethod(
      "state",
      arguments: [
        "focused": isKeyWindow,
        "maximized": isZoomed,
        "fullscreen": styleMask.contains(.fullScreen),
      ])
  }
}
