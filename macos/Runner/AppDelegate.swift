import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  // MARK: - Audience (external display) window
  //
  // PowerPoint-style presentation: the main window stays on the primary
  // display showing the presenter view (mini slide + controls), while a
  // second window — hosted by a second FlutterEngine running the
  // `audienceMain` entry point — goes fullscreen on the external display
  // and renders the actual slides. The presenter pushes slide state over
  // the `com.worshiplyrics/audience` channel; it is forwarded to the
  // audience engine over `com.worshiplyrics/audience_state`.

  private var audienceEngine: FlutterEngine?
  private var audienceWindow: NSWindow?
  private var audienceStateChannel: FlutterMethodChannel?
  private var audienceLifecycleChannel: FlutterMethodChannel?
  private var mainLifecycleChannel: FlutterMethodChannel?
  private var audienceReady = false
  private var closingAudience = false
  private var quitCleanupStarted = false
  private var quitCleanupFinished = false
  private var lastSync: [String: Any]?
  // Video transport commands (play/pause/seek) issued before the audience
  // Dart side is ready — flushed once it reports ready.
  private var pendingVideo: [[String: Any]] = []

  /// The main app window (set by MainFlutterWindow at launch), used by the
  /// small-auth-window resize channel.
  private var mainWindow: NSWindow?

  func setMainWindow(_ window: NSWindow) {
    mainWindow = window
  }

  /// Called from MainFlutterWindow once the main FlutterViewController
  /// exists (channels must be registered before Dart invokes them).
  func registerChannels(for flutterVC: FlutterViewController) {
    mainLifecycleChannel = FlutterMethodChannel(
      name: "com.worshiplyrics/app_lifecycle",
      binaryMessenger: flutterVC.engine.binaryMessenger)

    let channel = FlutterMethodChannel(
      name: "com.worshiplyrics/audience",
      binaryMessenger: flutterVC.engine.binaryMessenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "open":
        result(self.openAudience())
      case "sync":
        self.syncAudience(call.arguments)
        result(true)
      case "video":
        self.forwardVideo(call.arguments)
        result(true)
      case "close":
        self.closeAudience { result(true) }
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    // Window sizing: the auth gate shows a small window when signed out.
    let windowChannel = FlutterMethodChannel(
      name: "com.worshiplyrics/window",
      binaryMessenger: flutterVC.engine.binaryMessenger)
    windowChannel.setMethodCallHandler { call, result in
      switch call.method {
      case "resize":
        guard let args = call.arguments as? [String: Any],
              let w = args["width"] as? Double,
              let h = args["height"] as? Double,
              let window = self.mainWindow else {
          result(false)
          return
        }
        // minSize would clamp the small auth window; adjust it first.
        window.minSize = w < 900
          ? NSSize(width: 380, height: 480)
          : NSSize(width: 900, height: 600)
        let screen = NSScreen.main?.visibleFrame ?? .zero
        window.setFrame(
          NSRect(
            x: screen.midX - w / 2,
            y: screen.midY - h / 2,
            width: w,
            height: h),
          display: true)
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func openAudience() -> Bool {
    if closingAudience {
      NSLog("[audience] open ignored — previous window is still closing")
      return false
    }
    guard audienceWindow == nil else {
      NSLog("[audience] open ignored — window already exists")
      return true
    }
    NSLog("[audience] open: creating engine")

    let engine = FlutterEngine(name: "audience", project: nil)
    let lifecycleChannel = FlutterMethodChannel(
      name: "com.worshiplyrics/app_lifecycle",
      binaryMessenger: engine.binaryMessenger)
    let stateChannel = FlutterMethodChannel(
      name: "com.worshiplyrics/audience_state",
      binaryMessenger: engine.binaryMessenger)
    stateChannel.setMethodCallHandler { [weak self] call, result in
      if call.method == "ready" {
        NSLog("[audience] dart side ready")
        self?.audienceReady = true
        self?.replayLastSync()
        self?.flushPendingVideo()
        result(true)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }

    guard engine.run(withEntrypoint: "audienceMain") else {
      NSLog("[audience] ERROR: engine failed to start audienceMain")
      engine.shutDownEngine()
      return false
    }

    let vc = FlutterViewController(engine: engine, nibName: nil, bundle: nil)
    RegisterGeneratedPlugins(registry: vc)
    _ = vc.view // Force the view to load before any window transitions.

    // Create with the final style mask up front — AppKit throws if the
    // style mask of a content-ViewController window is modified later.
    // NOTE: .fullScreen must NOT be pre-set — AppKit treats its presence
    // as "already fullscreen" and toggleFullScreen would then try to EXIT
    // a session that doesn't exist (assertion crash). toggleFullScreen
    // adds the mask itself when entering.
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1280, height: 720),
      styleMask: [.titled, .closable, .resizable],
      backing: .buffered,
      defer: false)
    window.contentViewController = vc
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.isReleasedWhenClosed = false
    // Keep AppKit's default management AND allow fullscreen on any screen.
    window.collectionBehavior = [
      .managed, .fullScreenPrimary, .fullScreenAuxiliary,
    ]

    // External display when one is attached, otherwise the primary screen
    // (same fallback PowerPoint uses with a single monitor).
    let target = NSScreen.screens.dropFirst().first ?? NSScreen.screens.first
    if let target {
      NSLog("[audience] target screen: \(target.localizedName)")
      let size = window.frame.size
      let origin = NSPoint(
        x: target.frame.minX
          + max(0, (target.frame.width - size.width) / 2),
        y: target.frame.minY
          + max(0, (target.frame.height - size.height) / 2))
      window.setFrameOrigin(origin)
    } else {
      NSLog("[audience] WARNING: no screens found")
    }

    audienceEngine = engine
    audienceWindow = window
    audienceStateChannel = stateChannel
    audienceLifecycleChannel = lifecycleChannel
    audienceReady = false
    lastSync = nil
    pendingVideo.removeAll()

    window.makeKeyAndOrderFront(nil)
    // Enter fullscreen on the NEXT runloop turn, once the window is fully
    // on-screen — calling toggleFullScreen synchronously right after
    // creation trips AppKit's fullscreen transition controller.
    DispatchQueue.main.async { [weak self] in
      guard let self, self.audienceWindow === window else { return }
      NSLog("[audience] entering fullscreen")
      if !window.styleMask.contains(.fullScreen) {
        window.toggleFullScreen(nil)
      }
    }
    return true
  }

  private func syncAudience(_ arguments: Any?) {
    guard let map = arguments as? [String: Any] else { return }
    lastSync = map
    replayLastSync()
  }

  private func replayLastSync() {
    guard audienceReady, let map = lastSync else { return }
    audienceStateChannel?.invokeMethod("state", arguments: map)
  }

  /// Mirror a presenter-side video transport action (play/pause/seek) onto
  /// the audience window's player.
  private func forwardVideo(_ arguments: Any?) {
    guard let map = arguments as? [String: Any] else { return }
    guard audienceReady, let channel = audienceStateChannel else {
      pendingVideo.append(map)
      return
    }
    channel.invokeMethod("videoControl", arguments: map)
  }

  private func flushPendingVideo() {
    guard audienceReady, let channel = audienceStateChannel else { return }
    let queued = pendingVideo
    pendingVideo.removeAll()
    for map in queued {
      channel.invokeMethod("videoControl", arguments: map)
    }
  }

  /// Asks every Dart isolate to dispose its media_kit players before its
  /// engine shuts down. libmpv's worker threads must not invoke media_kit's
  /// Dart FFI wakeup callback once the isolate starts tearing down.
  private func disposeMedia(
    in channels: [FlutterMethodChannel],
    timeout: TimeInterval = 3.0,
    completion: @escaping () -> Void
  ) {
    guard !channels.isEmpty else {
      completion()
      return
    }
    let group = DispatchGroup()
    let lock = NSLock()
    var finished = false
    let finish = {
      lock.lock()
      let alreadyFinished = finished
      finished = true
      lock.unlock()
      if !alreadyFinished {
        DispatchQueue.main.async(execute: completion)
      }
    }
    for channel in channels {
      group.enter()
      channel.invokeMethod("disposeMedia", arguments: nil) { _ in
        group.leave()
      }
    }
    group.notify(queue: .main) { finish() }
    DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { finish() }
  }

  private func closeAudience(completion: (() -> Void)? = nil) {
    guard let engine = audienceEngine, let window = audienceWindow else {
      completion?()
      return
    }
    if closingAudience {
      completion?()
      return
    }
    closingAudience = true
    NSLog("[audience] close")
    let channels = audienceLifecycleChannel.map { [$0] } ?? []
    disposeMedia(in: channels, timeout: 2.0) { [weak self] in
      guard let self else {
        engine.shutDownEngine()
        completion?()
        return
      }
      window.close()
      if self.audienceEngine === engine {
        self.audienceWindow = nil
        self.audienceEngine = nil
        self.audienceStateChannel = nil
        self.audienceLifecycleChannel = nil
        self.audienceReady = false
        self.lastSync = nil
        self.pendingVideo.removeAll()
      }
      engine.shutDownEngine()
      self.closingAudience = false
      completion?()
    }
  }

  override func applicationShouldTerminate(
    _ sender: NSApplication
  ) -> NSApplication.TerminateReply {
    if quitCleanupFinished {
      return .terminateNow
    }
    if quitCleanupStarted {
      return .terminateLater
    }
    var channels: [FlutterMethodChannel] = []
    if let channel = mainLifecycleChannel {
      channels.append(channel)
    }
    if let channel = audienceLifecycleChannel {
      channels.append(channel)
    }
    guard !channels.isEmpty else {
      quitCleanupFinished = true
      return .terminateNow
    }
    quitCleanupStarted = true
    NSLog("[lifecycle] quit requested — disposing media in \(channels.count) engine(s)")
    disposeMedia(in: channels) { [weak self] in
      guard let self else { return }
      self.quitCleanupStarted = false
      self.quitCleanupFinished = true
      NSLog("[lifecycle] media cleanup finished — terminating")
      sender.reply(toApplicationShouldTerminate: true)
    }
    return .terminateLater
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
