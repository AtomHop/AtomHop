import AppKit
import SwiftUI

// Only linked into the test runner. Never activates an OS provider.
@main enum Integration {
  @MainActor static func main() {
    signal(SIGPIPE, SIG_IGN)
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    Task { @MainActor in
      do {
        try await run()
        print("Desktop integration passed")
        exit(0)
      } catch {
        print(
          "Desktop fixture failed", String(describing: type(of: error)),
          (error as? CoreError)?.message ?? "")
        exit(1)
      }
    }
    app.run()
  }

  @MainActor static func until(_ label: String, _ condition: () -> Bool) async throws {
    for _ in 0..<160 {
      if condition() { return }
      try await Task.sleep(for: .milliseconds(60))
    }
    throw CoreError(label)
  }

  // Only the clean hosted Mac is allowed to show a real application window.
  // Use the unmodified executable from the ZIP. No testing paths in the app.
  @MainActor static func windowCheck(app: URL) async throws {
    let child = Process()
    child.executableURL = app
    child.standardInput = FileHandle.nullDevice
    child.standardOutput = FileHandle.nullDevice
    child.standardError = FileHandle.nullDevice
    try child.run()
    defer { if child.isRunning { child.terminate() } }
    let owned = child.processIdentifier
    try await until("unpacked window") {
      guard child.isRunning, let instance = NSRunningApplication(processIdentifier: owned),
        instance.bundleIdentifier == "io.atomhop.desktop", instance.isFinishedLaunching,
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID)
          as? [[String: Any]]
      else { return false }
      return windows.contains { window in
        guard window[kCGWindowOwnerPID as String] as? pid_t == owned,
          window[kCGWindowLayer as String] as? Int == 0,
          let bounds = window[kCGWindowBounds as String] as? [String: Any],
          let width = bounds["Width"] as? Double, let height = bounds["Height"] as? Double
        else { return false }
        return width >= 900 && height >= 580
      }
    }
    guard child.isRunning, let instance = NSRunningApplication(processIdentifier: owned),
      instance.bundleIdentifier == "io.atomhop.desktop", instance.terminate()
    else { throw CoreError("request app quit") }
    try await until("app quit") { !child.isRunning }
    guard child.terminationReason == .exit && child.terminationStatus == 0 else {
      throw CoreError("unpacked app exit")
    }
    print("Unpacked application displayed its main window and quit normally")
  }

  @MainActor static func render<V: View>(
    _ root: V, _ name: String, dark: Bool = false, width: CGFloat = 960, height: CGFloat = 650
  ) async throws {
    let view = NSHostingView(rootView: root)
    if width >= 500 { view.sizingOptions = [] }
    let frame = NSRect(x: -8000, y: -8000, width: width, height: height)
    let w = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    w.contentView = view
    w.setContentSize(frame.size)
    if width < 500 {
      view.layoutSubtreeIfNeeded()
      let h = ceil(view.fittingSize.height)
      guard h > 110 && h < 540 else { throw CoreError("panel sizing \(name) \(h)") }
      w.setContentSize(NSSize(width: width, height: h))
    }
    w.orderBack(nil)
    defer {
      w.orderOut(nil)
      w.close()
    }
    try await Task.sleep(for: .milliseconds(260))
    view.layoutSubtreeIfNeeded()
    view.displayIfNeeded()
    guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
      throw CoreError("bitmap")
    }
    view.cacheDisplay(in: view.bounds, to: rep)
    let file = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
      .appendingPathComponent(name + ".png")
    guard let content = rep.representation(using: .png, properties: [:]), content.count > 2000
    else { throw CoreError("empty preview") }
    try content.write(to: file)
    print("view", name, rep.pixelsWide, rep.pixelsHigh)
  }

  @MainActor static func run() async throws {
    let env = ProcessInfo.processInfo.environment
    precondition(env["ATOMHOP_DESKTOP_TEST"] == "1" && getuid() != 0)
    let app = URL(fileURLWithPath: CommandLine.arguments[1])
    let dir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let port = Int(CommandLine.arguments[2])!
    let core = Core(state: dir.appendingPathComponent("state"))
    precondition(!core.hasProfile && app.path.hasSuffix("/Contents/MacOS/AtomHop"))
    let m = Model(core: core)
    let bundle = app.deletingLastPathComponent().deletingLastPathComponent()
    let plist = try Data(contentsOf: bundle.appendingPathComponent("Info.plist"))
    let metadata = try PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any]
    precondition(metadata?["AtomHopRelease"] as? String == Core.version)
    precondition(!FileManager.default.fileExists(atPath: bundle.appendingPathComponent("Helpers").path))
    let wrong = dir.appendingPathComponent("wrong.pkg")
    try Data("not an installer".utf8).write(to: wrong)
    do {
      try Provider.validate(wrong)
      fatalError("invalid provider accepted")
    } catch is CoreError {}
    if let pkg = env["CHECK_VENDOR_PACKAGE"] { try Provider.validate(URL(fileURLWithPath: pkg)) }
    precondition(!m.lit && !m.running)
    if env["SNAPSHOTS"] == "1" { try await render(Root(m: m), "Welcome") }
    var prefs = Preferences()
    prefs.port = port
    let data = Data(
      """
      mixed-port: 7897
      allow-lan: true
      proxies:
        - {name: "Tokyo", type: trojan, server: 127.0.0.1, port: 9, password: fixture-only}
        - {name: "Singapore", type: anytls, server: 127.0.0.1, port: 9, password: fixture-only}
      atomhop:
        capture:
          mode: transparent
          include: [{platform: macos, process: "ignored"}]
      """.utf8)
    let imported = try await core.update(.yaml(data), prefs)
    precondition(
      imported.nodes.count == 2 && imported.mixedPort == port
        && imported.capture.applications.isEmpty)
    do {
      _ = try await core.update(.subscription("http://invalid.test"), prefs)
      fatalError("HTTP URL accepted")
    } catch is CoreError {}
    for invalid in [Data("proxies: [".utf8), Data(repeating: 65, count: 4 * 1024 * 1024 + 1)] {
      do {
        _ = try await core.update(.yaml(invalid), prefs)
        fatalError("Invalid data replaced the saved profile")
      } catch is CoreError {}
    }
    let reload = try await core.load()
    precondition(reload.nodes == imported.nodes)
    m.profile = reload
    m.addApp("org.example.fixture")
    try await until("add") { !m.busy }
    precondition(m.settings.applications == ["org.example.fixture"] && m.settings.trial == 30)
    m.start()
    precondition(!m.running)
    m.toggle()
    precondition(!m.running && (m.panel == .install || m.panel == .enable))
    m.panel = nil
    if env["SNAPSHOTS"] == "1" {
      m.page = .applications
      try await render(Root(m: m), "Applications")
      m.page = .settings
      try await render(Root(m: m), "Settings")
      // Render the read-only state of every prompt. Never confirm a system action.
      let prompts: [(Panel, String)] = [
        (.application, "AddProcess"), (.subscription, "Subscription"), (.enable, "AppConsent"),
        (.terms, "WarpConsent"), (.install, "Installer"),
      ]
      for (kind, name) in prompts {
        let sheet = Sheet(m: m, kind: kind).background(Color(nsColor: .windowBackgroundColor))
        try await render(sheet, name, width: 440, height: 420)
      }
      precondition(!m.running && !m.installing && !core.hasWarpDevice)
    }
    m.removeApp("org.example.fixture")
    try await until("remove") { !m.busy }
    precondition(
      m.settings.applications.isEmpty && m.settings.trial == nil && m.settings.warp == "off")
    m.page = .overview
    // A configuration change since the last confirmation must not start a service.
    var changed = prefs
    changed.port = port == 17897 ? 17898 : 17897
    _ = try await core.update(.reuse, changed)
    m.start()
    try await until("stale profile") { !m.running }
    precondition(m.settings == changed && m.message != nil)
    m.message = nil
    m.profile = try await core.update(.reuse, prefs)
    let unavailable = Int(CommandLine.arguments[3])!
    changed.port = unavailable
    m.profile = try await core.update(.reuse, changed)
    m.start()
    try await until("busy port") { !m.running }
    precondition(m.message?.contains("port") == true)
    m.profile = try await core.update(.reuse, prefs)
    for _ in 0..<12 {
      m.start()
      m.stop()
    }
    m.start()
    try await until("embedded session") { m.stage == .active || m.stage == .stopped }
    guard m.stage == .active && m.snapshot != nil else {
      throw CoreError("start \(m.status) \(m.message ?? "no message")")
    }
    precondition(m.snapshot?.capture.requested == false && m.snapshot?.mixedPort == port)
    do {
      _ = try await core.update(.reuse, changed)
      fatalError("owner lock bypassed")
    } catch is CoreError {}
    precondition(!FileManager.default.fileExists(
      atPath: core.state.appendingPathComponent("control.sock").path))
    m.select("unknown-exit")
    try await until("invalid route rejected") { !m.busy }
    precondition(m.message != nil && m.running && !m.lit)
    m.message = nil
    try Data().write(to: dir.appendingPathComponent("ready"))
    try await until("payload accounting") {
      (m.snapshot?.traffic.downloaded ?? 0) >= 11 && (m.snapshot?.traffic.uploaded ?? 0) >= 11
    }
    m.stop()
    try await until("normal shutdown") { !m.running }
    precondition(
      !m.lit && m.message == nil
        && !FileManager.default.fileExists(
          atPath: core.state.appendingPathComponent("control.sock").path)
    )
    // Reopen the same listener in the same host. An old session must not
    // keep a worker, the instance lock or its listener alive.
    for _ in 0..<3 {
      m.start()
      try await until("restart") { m.stage == .active || m.stage == .stopped }
      precondition(m.stage == .active && m.snapshot?.mixedPort == port)
      m.stop()
      try await until("stop after restart") { !m.running }
      precondition(m.message == nil)
    }
    print("In-process snapshots, route errors, port ownership, loopback echo and restart passed")
    let previous = try await core.load()
    var auto = prefs
    auto.warp = "auto"
    m.profile = try await core.update(.reuse, auto)
    m.toggle()
    precondition(m.panel == .terms && !m.running && !core.hasWarpDevice)
    m.panel = nil
    m.profile = try await core.update(.reuse, prefs)
    precondition(m.profile == previous)
    m.search = "tRojan"
    precondition(m.filtered.count == 1)
    m.search = ""
    if env["SNAPSHOTS"] == "1" {
      try await render(Root(m: m), "Stopped")
      let sample = Data(
        """
        {"schema":1,"version":"\(Core.version)","service":"running","online":true,"mixed_port":17897,
          "selection":"auto","node":"Tokyo","ingress":"ordinary","proxy_state":"verified",
          "switch_reason":"startup","last_probe_ms":36,"healthy":2,
          "warp":{"state":"disabled","identity_ready":false,"in_use":false,"healthy_candidates":0},
          "capture":{"phase":"explicit","requested":false,"attached":false,"verified":false},
          "traffic":{"uploaded":1200,"downloaded":8200,"active_tcp":3},
          "connections":{"explicit":5,"udp":1,"rejected":0}}
        """.utf8)
      m.snapshot = try Core.decoder().decode(Snapshot.self, from: sample)
      var preview = prefs
      preview.port = 17897
      m.profile = try await core.update(.reuse, preview)
      m.stage = .active
      precondition(m.lit)
      var history = History()
      var down: UInt64 = 0
      var up: UInt64 = 0
      for n in 1...33 {
        down += UInt64((n * 41941) % 325807 + (n % 7) * 51799)
        up += UInt64((n * 31457) % 180101)
        history.sample(
          Snapshot.Traffic(uploaded: up, downloaded: down, activeTcp: 3), at: Double(n))
      }
      precondition(history.down.count == 32)
      m.history = history
      try await render(Root(m: m), "Overview")
      try await render(Root(m: m), "Overview-Dark", dark: true)
      try await render(QuickPanel(m: m), "Menu", width: 354, height: 300)
      try await render(QuickPanel(m: m), "Menu-Dark", dark: true, width: 354, height: 300)
      m.page = .routes
      try await render(Root(m: m), "Routes")
      m.stage = .stopped
    }
    if env["ATOMHOP_CHECK_WINDOW"] == "1" { try await windowCheck(app: app) }
  }
}
