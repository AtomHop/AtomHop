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

  @MainActor static func workspace(dir: URL, resources: URL, pictures: Bool) async throws {
    let suite = "io.atomhop.tests." + UUID().uuidString
    let prefs = UserDefaults(suiteName: suite)!
    defer { prefs.removePersistentDomain(forName: suite) }
    let m = WorkspaceModel(preferences: prefs, resources: resources.deletingLastPathComponent())
    precondition(m.language == .system)
    precondition(AppLanguage.system.resolved(["zh-Hans-US"]) == .chinese)
    precondition(AppLanguage.system.resolved(["zh_Hant_TW"]) == .chinese)
    precondition(AppLanguage.system.resolved(["fr", "zh"]) == .en)
    precondition(AppLanguage.en.resolved(["zh"]) == .en)
    precondition(AppLanguage.chinese.resolved(["en-US"]) == .chinese)
    m.language = .chinese
    precondition(m.copybook.chinese.count >= 180 && m.t("Configuration") != "Configuration")
    precondition(m.localizedIssue("Invalid overwrite at line 17").contains("17"))
    precondition(m.t("Lines %@ match all traffic and will be ignored. Your default route stays unchanged.", "4, 7").contains("4, 7"))
    precondition(WorkspaceModel(preferences: prefs).language == .chinese)
    m.language = .en
    precondition(m.t("Configuration") == "Configuration")
    precondition(AppLanguage.saved(prefs) == .en)
    print("Language selection, system fallback, signed translations and preference persistence passed")
    let path = dir.appendingPathComponent("library")
    // No real provider or Cloudflare enrollment runs in the UI fixture.
    for attempt in 0..<2 {
      let denied = WorkspaceModel()
      var declined = false
      var closed = false
      denied.onDecline = { _ in declined = true }
      denied.onQuit = { closed = true }
      denied.load(state: path, resources: resources, discover: false)
      try await until("approval prompt") { !denied.busy }
      precondition(!denied.ready && !denied.running && denied.servers.isEmpty)
      if pictures && attempt == 0 { try await render(Root(m: denied), "Access") }
      denied.toggle()
      denied.decline()
      precondition(declined && !denied.running)
      denied.quit()
      try await until("exit on decline") { closed }
    }
    let locked = Workspace()
    let initial = try await locked.open(path, resources: resources, updates: false)
    precondition(!initial.authorized && initial.servers == nil)
    for request in [["op": "overwrite"], ["op": "checkOverwrite"], ["op": "start"], ["op": "import"], ["op": "authorize"]] {
      do {
        _ = try await locked.call(request)
        fatalError("Unapproved operation succeeded")
      } catch is CoreError {}
    }
    try await locked.close()
    let receipt = path.appendingPathComponent("access-v1.json")
    precondition(
      FileManager.default.createFile(
        atPath: receipt.path, contents: Data("true".utf8), attributes: [.posixPermissions: 0o600]))
    print("First launch, decline, repeat prompt and core access checks passed")
    m.agents = [
      Agent(
        id: "codex", title: "Codex", icon: "chevron.left.forwardslash.chevron.right",
        targets: ["org.example.codex"], scope: "Entire app and embedded tools"),
      Agent(id: "claude", title: "Claude Code", icon: "asterisk", targets: ["org.example.claude"]),
      Agent(
        id: "editor", title: "VS Code", icon: "curlybraces", targets: ["org.example.editor"],
        scope: "Entire app, including Codex and Claude Code"),
      Agent(id: "agy", title: "Antigravity", icon: "triangle", targets: ["org.example.agy"]),
    ]
    m.load(state: path, resources: resources, discover: false)
    try await until("workspace open") { !m.busy }
    guard m.ready, m.coverage == .balanced else { throw CoreError(m.message ?? "workspace") }
    precondition(m.ruleCount == 0 && m.overwrite.isEmpty)
    let dns = "dns:\n  proxy-server-nameserver:\n    - https://dns.google/dns-query"
    let dnsReview = await OverwriteReview.check(dns, in: m)
    precondition(dnsReview.issue == nil && dnsReview.canSave(dns, current: ""))
    _ = try await m.submitOverwrite(dns, confirmed: true)
    precondition(m.overwrite == dns && m.ruleCount == 0)
    _ = try await m.submitOverwrite("", confirmed: true)
    precondition(m.overwrite.isEmpty && m.ruleCount == 0)
    print("DNS-only override and automatic reset passed")
    let rules = "rules:\n  - DOMAIN-SUFFIX,example.org,DIRECT\n  - DOMAIN,docs.example.net,PROXY\n  - MATCH,REJECT\n  - IP-CIDR6,::/0,PROXY\n" + dns
    let invalid = "rules:\n  - DOMAIN,docs.example.org,DIREKT"
    let review = await OverwriteReview.check(rules, in: m)
    precondition(review.issue == nil && review.ignored == [4, 5])
    precondition(review.canSave(rules, current: ""))
    precondition(!review.canSave(invalid, current: ""))
    precondition(!review.canSave(rules, current: rules))
    for bad in [invalid, "rules:\n  - MATCH,DIREKT", "rules:\n - [bad", "dns: true",
                dns.replacingOccurrences(of: "https://", with: "http://"),
                "rules:\n  - IP-CIDR,0.0.0.0/0,TYPO", String(repeating: "#", count: 131073)] {
      let blocked = await OverwriteReview.check(bad, in: m)
      precondition(blocked.issue != nil && !blocked.canSave(bad, current: ""))
    }
    let clear = await OverwriteReview.check("", in: m)
    precondition(clear.canSave("", current: rules))
    precondition(m.overwrite.isEmpty && !m.busy)
    print("Invalid, stale, oversized and unchanged drafts cannot be saved")
    let ignored = try await m.submitOverwrite(rules, confirmed: false)
    precondition(ignored == [4, 5] && m.overwrite.isEmpty)
    _ = try await m.submitOverwrite(rules, confirmed: true)
    precondition(m.overwrite == rules && m.ruleCount == 2)
    let url = path.appendingPathComponent("overwrite.json")
    let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
    precondition((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    let original = try Data(contentsOf: url)
    do {
      _ = try await m.submitOverwrite("rules:\n  - DOMAIN,hidden.example.org,UNKNOWN", confirmed: true)
      fatalError("Accepted malformed rules")
    } catch let e as CoreError {
      precondition(e.message == "Invalid overwrite at line 2")
    }
    let unchanged = try Data(contentsOf: url)
    precondition(original == unchanged && m.overwrite == rules && m.ruleCount == 2)
    if pictures { try await render(Root(m: m), "Welcome") }
    let names = [
      "Tokyo 01", "Singapore", "Los Angeles", "Frankfurt", "London", "Osaka", "Seoul", "Toronto",
      "New York", "Paris", "Stockholm", "Melbourne",
    ]
    var rows = [[String: Any]]()
    for (i, title) in names.enumerated() {
      let kind = ["trojan", "anytls", "hysteria2"][i % 3]
      rows.append([
        "name": title, "server": "127.0.0.1", "type": kind, "port": 15000 + i,
        "password": "fixture-only",
      ])
    }
    let bytes = try JSONSerialization.data(withJSONObject: [
      "proxies": rows, "rules": ["MATCH,DIRECT"],
    ])
    m.send(["op": "import", "group": "Pacific"], data: bytes)
    try await until("import") { !m.busy }
    guard m.servers.count == 12, m.empty == ["system"] else {
      throw CoreError(m.message ?? "catalog")
    }
    let mixed = try JSONSerialization.data(withJSONObject: [
      "proxies": [rows[0].merging(["icon": "private"]) { _, new in new },
        rows[1].merging(["unknown-private": "private"]) { _, new in new }],
    ])
    m.send(["op": "import", "group": "Pacific"], data: mixed)
    try await until("partial import") { !m.busy }
    guard let reason = m.notice?.skipReasons?.first, m.notice?.skipped == 1,
      m.notice?.duplicate == 1, reason.index == 2, reason.field == "unknown-option"
    else { throw CoreError("Expected a redacted explanation for the unsupported server") }
    let english = m.skipDescription(reason)
    precondition(english.contains("unrecognized") && !english.contains("private"))
    m.language = .chinese
    precondition(m.skipDescription(reason).contains("2") && m.skipDescription(reason) != english)
    m.language = .en
    let failure = CoreError.report(2, detail: Data("No supported servers (1 unknown-option)".utf8))
    precondition(failure.message.contains("unrecognized"))
    print("Localized import diagnostics and redaction passed")
    m.notice = nil
    let ids = m.servers.map(\.id)
    m.toggle()
    precondition(m.sheet == .empty && !m.running)
    m.sheet = nil
    m.set("system", Array(ids.prefix(3)))
    try await until("system") { !m.busy }
    m.move(ids[0], group: "codex", enabled: true)
    try await until("agent") { !m.busy }
    precondition(m.groups["codex"] == [ids[0]] && m.groups["system"]?.count == 3)
    m.move(ids[0], group: "codex", enabled: false)
    try await until("empty agent") { !m.busy }
    precondition(!m.follows("codex") && m.empty == ["codex"])
    m.toggle()
    precondition(m.sheet == .empty && !m.running)
    m.sheet = nil
    m.undo()
    try await until("undo") { !m.busy }
    precondition(m.groups["codex"] == [ids[0]])
    m.send(["op": "coverage", "level": "extended"])
    try await until("slider") { !m.busy }
    precondition(m.coverage == .extended)
    m.send(["op": "import", "group": "Pacific"], data: bytes)
    try await until("merge") { !m.busy }
    precondition(m.coverage == .extended && m.servers.count == 12)
    precondition(m.overwrite == rules && m.ruleCount == 2)
    let membership = m.groups
    m.language = .chinese
    precondition(m.groups == membership && m.coverage == .extended && m.title("system") != "System Route")
    m.language = .en
    m.notice = nil
    let memberships = m.groups
    m.readings = [
      ids[0]: ["ordinary": Reading(at: 1, ms: 40)], ids[1]: ["ordinary": Reading(at: 1, ms: 9)],
      ids[2]: ["ordinary": Reading(at: 1, ms: nil)],
    ]
    m.order = .latency
    m.descending = false
    precondition(Array(m.ordered(m.servers, in: nil).prefix(2).map(\.id)) == [ids[1], ids[0]])
    m.descending = true
    precondition(Array(m.ordered(m.servers, in: "system").prefix(2).map(\.id)) == [ids[0], ids[1]])
    m.order = .name
    precondition(m.ordered(m.servers, in: nil).first?.name == "Toronto")
    m.descending = false
    precondition(m.ordered(m.servers, in: "codex").first?.name == "Frankfurt")
    precondition(m.groups == memberships && m.servers.map(\.id) == ids)
    precondition(m.servers.matching("SINGAPORE").map(\.id) == [ids[1]])
    print(
      "Name and latency sort, reverse order, unknowns last, search and membership isolation passed")
    m.readings = [:]
    precondition(m.indicator("system") == .stopped && m.indicator("codex") == .stopped)
    precondition(m.indicator("editor") == .inherited)
    m.running = true
    precondition(m.indicator("system") == .checking)
    let good = RouteState(
      node: ids[0], ms: 36, ingress: "ordinary", reason: "available", online: true,
      verified: true, observed: true, uploaded: 10, downloaded: 15)
    m.routes = ["system": good, "codex": good]
    precondition(m.indicator("system") == .ready && m.indicator("codex") == .ready)
    precondition(m.indicator("editor") == .inherited)
    m.routes["codex"] = RouteState(
      node: nil, ms: nil, ingress: nil, reason: "unavailable", online: true, verified: false,
      observed: false, uploaded: 0, downloaded: 0)
    precondition(m.indicator("codex") == .unavailable && m.indicator("system") == .ready)
    m.running = false
    precondition(m.indicator("codex") == .stopped && m.indicator("system") == .stopped)
    m.routes = [:]
    print("Stopped, checking, healthy, unavailable and inherited states passed")
    if pictures {
      try await render(Root(m: m), "Stopped")
      m.page = "settings"
      try await render(Root(m: m), "Configuration")
      try await render(WorkspaceSheet(m: m, kind: .importYAML), "Import", width: 452, height: 320)
      m.page = "system"
      m.running = true
      m.routes = [
        "system": RouteState(
          node: ids[0], ms: 36, ingress: "ordinary", reason: "available", online: true,
          verified: true, observed: true, uploaded: 10, downloaded: 15),
        "codex": RouteState(
          node: nil, ms: nil, ingress: nil, reason: "unavailable", online: true, verified: false,
          observed: false, uploaded: 0, downloaded: 0),
      ]
      m.rates = ["system": Rates(down: 2_671_456, up: 110124)]
      for (i, id) in ids.enumerated() {
        m.readings[id] = ["ordinary": Reading(at: 1, ms: 36 + i * 13)]
      }
      m.order = .latency
      try await render(Root(m: m), "System")
      try await render(Root(m: m), "System-Dark", dark: true)
      m.page = "settings"
      try await render(Root(m: m), "Configuration-Latency", dark: true)
      m.language = .chinese
      precondition(m.running && m.groups == membership && m.ruleCount == 2)
      try await render(Root(m: m), "Configuration-Chinese", width: 930, height: 620)
      try await render(
        WorkspaceSheet(m: m, kind: .overwrite)
          .frame(width: 560, height: 445).background(Color(nsColor: .windowBackgroundColor)),
        "Overwrite-Chinese", dark: true, width: 560, height: 445)
      try await render(
        OverwriteEditor(m: m, initial: invalid).padding(26)
          .frame(width: 560, height: 445).background(Color(nsColor: .windowBackgroundColor)),
        "Invalid-Draft", width: 560, height: 445)
      m.routes["codex"] = good
      m.page = "system"
      try await render(Root(m: m), "System-Chinese", dark: true)
      m.language = .en
      m.page = "codex"
      try await render(Root(m: m), "Agent")
      m.page = "editor"
      try await render(Root(m: m), "Inherited", width: 930, height: 620)
      m.running = false
    }
    m.set("codex", nil)
    try await until("inherit") { !m.busy }
    precondition(m.follows("codex"))
    m.send(["op": "remove", "id": ids[0]])
    try await until("remove server") { !m.busy }
    precondition(m.groups["system"] == Array(ids[1...2]))
    var done = false
    m.onQuit = { done = true }
    m.quit()
    try await until("close library") { done }
    let fresh = Workspace()
    let read = try await fresh.open(path, resources: resources, updates: false)
    precondition(read.level == .extended && read.groups == m.groups && read.servers?.count == 11)
    let again = try await fresh.call(["op": "import", "group": "Pacific"], data: bytes)
    precondition(again.report?.deleted == 1 && again.servers?.count == 11)
    precondition(read.overwrite == rules && read.ruleCount == 2)
    let status = try await fresh.call(["op":"status"])
    precondition(status.overwrite == nil)
    let empty = try await fresh.call(["op":"overwrite"])
    precondition(empty.overwrite == "" && empty.ruleCount == 0)
    print("Overwrite validation, ignored lines, private save, import isolation, restart and reset passed")
    try await fresh.close()
    print("Workspace import, sharing, empty route, undo, coverage, removal and reopen passed")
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
    let metadata =
      try PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any]
    precondition(metadata?["AtomHopRelease"] as? String == Core.version)
    precondition(
      !FileManager.default.fileExists(atPath: bundle.appendingPathComponent("Helpers").path))
    for version in ["4.1.3", "4.3.0", "4.10.1"] { precondition(ah_provider_supported(version)) }
    for version in ["4.1.2", "4.1.3-beta", "4.2.0", "5.0", ""] {
      precondition(!ah_provider_supported(version))
    }
    print("Installed provider compatibility matches the shared engine")
    try Provider.validate(bundle.appendingPathComponent("Resources/ProxyBridge.pkg"))
    let wrong = dir.appendingPathComponent("wrong.pkg")
    try Data("not an installer".utf8).write(to: wrong)
    do {
      try Provider.validate(wrong)
      fatalError("invalid provider accepted")
    } catch is CoreError {}
    if let pkg = env["CHECK_VENDOR_PACKAGE"] { try Provider.validate(URL(fileURLWithPath: pkg)) }
    precondition(!m.lit && !m.running)
    try await workspace(
      dir: dir, resources: bundle.appendingPathComponent("Resources/Coverage"),
      pictures: env["SNAPSHOTS"] == "1")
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
    precondition(
      !FileManager.default.fileExists(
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
    if env["ATOMHOP_CHECK_WINDOW"] == "1" { try await windowCheck(app: app) }
  }
}
