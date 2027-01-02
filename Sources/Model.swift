import AppKit
import SwiftUI

enum Coverage: String, Codable, CaseIterable, Identifiable {
  case minimal, balanced, extended, full
  var id: String { rawValue }
  var hint: String {
    switch self {
    case .minimal: return "Saves proxy data. Some sites may not load."
    case .balanced: return "Uses the proxy for common online services."
    case .extended: return "Covers more sites and uses more proxy data."
    case .full:
      return "Routes all supported public traffic through the proxy. Highest proxy data use."
    }
  }
}
struct Server: Decodable, Identifiable, Equatable {
  let id: String
  let source: String
  let sources: [String]
  let name: String
  let kind: String
  var label: String {
    switch kind.lowercased() {
    case "hy2", "hysteria2": return "Hysteria 2"
    case "vmess": return "VMess"
    case "vless": return "VLESS"
    case "anytls": return "AnyTLS"
    default: return kind.capitalized
    }
  }
}
struct RouteState: Decodable {
  let node: String?
  let ms: Int?
  let ingress: String?
  let reason: String
  let online: Bool
  let verified: Bool
  let observed: Bool
  let uploaded: UInt64
  let downloaded: UInt64
}
struct Reading: Decodable {
  let at: UInt64
  let ms: Int?
}
struct ImportReport: Decodable {
  struct Skip: Decodable, Identifiable {
    let index: Int
    let field: String
    var id: Int { index }
  }
  let skipReasons: [Skip]?
  let ignoredSkipVerify: Int?
  enum CodingKeys: String, CodingKey {
    case added, duplicate, changed, deleted, skipped
    case skipReasons = "skip_reasons"
    case ignoredSkipVerify = "ignored_skip_verify"
  }
  let added, duplicate, changed, deleted, skipped: Int
  var summary: String {
    "\(added) added · \(duplicate) duplicates · \(changed) changed · \(deleted) previously removed · \(skipped) unsupported"
  }
}
struct Response: Decodable {
  let servers: [Server]?
  let groups: [String: [String]]?
  let level: Coverage?
  let running: Bool
  let routes: [String: RouteState]
  let readings: [String: [String: Reading]]?
  let authorized: Bool
  let warp: Bool?
  let report: ImportReport?
  let warning: String?
  let overwrite: String?
  let ignored: [Int]?
  let ruleCount: Int?
}

actor Workspace {
  private var handle: OpaquePointer?
  func open(_ root: URL, resources: URL, updates: Bool) throws -> Response {
    guard handle == nil else { throw CoreError("Workspace already open.") }
    _ = try consume(ah_workspace_open(root.path, resources.path, updates, &handle))
    return try call(["op": "read"])
  }
  func call(_ request: [String: Any], data: Data = Data()) throws -> Response {
    guard let handle else { throw CoreError("The workspace is unavailable.") }
    let json = String(decoding: try JSONSerialization.data(withJSONObject: request), as: UTF8.self)
    let output = try data.withUnsafeBytes { buffer in
      try consume(
        ah_workspace_call(handle, json, buffer.bindMemory(to: UInt8.self).baseAddress, data.count))
    }
    return try JSONDecoder().decode(Response.self, from: output)
  }
  func close() throws {
    let old = handle
    handle = nil
    _ = try consume(ah_workspace_close(old))
  }
}

enum ServerOrder: String, CaseIterable, Identifiable {
  case name, latency
  var id: String { rawValue }
  var title: String { rawValue.capitalized }
}

enum Dialog: String, Identifiable {
  case importYAML, empty, host, overwrite
  var id: String { rawValue }
}
struct Move {
  var group: String
  var before: [String]?
}
struct Rates {
  let down: Double
  let up: Double
  static func display(_ speed: Double?) -> String {
    guard let speed else { return "—" }
    if speed < 1024 { return "\(Int(speed)) B/s" }
    return speed < 1_048_576
      ? String(format: "%.0f KB/s", speed / 1024) : String(format: "%.2f MB/s", speed / 1_048_576)
  }
}
@MainActor final class WorkspaceModel: ObservableObject {
  let copybook: Copybook
  private let preferences: UserDefaults
  var onLanguage: (() -> Void)?
  @Published private(set) var resolvedLanguage: AppLanguage
  @Published var language: AppLanguage {
    didSet {
      preferences.set(language.rawValue, forKey: AppLanguage.key)
      refreshLanguage()
    }
  }
  func refreshLanguage() {
    resolvedLanguage = language.resolved()
    onLanguage?()
    onState?(running, t(running ? "Running" : "Stopped"))
  }
  init(preferences: UserDefaults = .standard, resources: URL? = Bundle.main.resourceURL) {
    self.preferences = preferences
    copybook = Copybook(resources)
    let saved = AppLanguage.saved(preferences)
    language = saved
    resolvedLanguage = saved.resolved()
  }
  @Published private(set) var overwrite = ""
  @Published private(set) var ruleCount = 0
  @Published var page = "system"
  @Published var sheet: Dialog?
  @Published var servers: [Server] = []
  @Published var groups: [String: [String]] = ["system": []]
  @Published var routes: [String: RouteState] = [:]
  @Published var agents: [Agent] = []
  @Published var readings: [String: [String: Reading]] = [:]
  @Published var rates: [String: Rates] = [:]
  @Published var coverage: Coverage = .balanced
  @Published var busy = false
  @Published var running = false
  @Published var ready = false
  @Published var waitingForInstaller = false
  @Published var checkingAccess = false
  var onDecline: ((String?) -> Void)?
  private var scanInstalled = true
  @Published var message: String?
  @Published var notice: ImportReport?
  var importSummary: String {
    guard let r = notice else { return "" }
    return t("%d added · %d duplicates · %d changed · %d previously removed · %d unsupported",
      r.added, r.duplicate, r.changed, r.deleted, r.skipped)
  }
  func skipDescription(_ item: ImportReport.Skip) -> String {
    let reason: String
    switch item.field {
    case "local-address": reason = t("This entry points to this Mac.")
    case "unknown-option": reason = t("An unrecognized server setting was found.")
    case "display-metadata": reason = t("A label or icon must be text.")
    case "type": reason = t("The protocol is missing or unsupported.")
    case "credentials": reason = t("The sign-in details are missing or invalid.")
    case "name": reason = t("The server name is missing or invalid.")
    case "server", "port": reason = t("Check the server address and port.")
    default:
      // Never display an arbitrary key or value from a private YAML document.
      let known = ["network", "alpn", "udp", "tls", "sni", "ip-version", "tfo", "mptcp",
        "grpc-opts", "ws-opts", "smux", "dialer-proxy", "packet-encoding", "ports",
        "hop-interval", "client-fingerprint", "fingerprint", "flow", "cipher", "alterId"]
      reason = known.contains(item.field)
        ? t("Check the %@ setting.", item.field)
        : t("A server setting is invalid or unsupported.")
    }
    return t("Server %d · %@", item.index, reason)
  }
  @Published var lastMove: Move?
  @Published var removing: Server?
  var proposedHost: (String, String)?
  @Published var providerReady = false
  @Published var search = ""
  @Published var order =
    ServerOrder(rawValue: UserDefaults.standard.string(forKey: "serverOrder") ?? "") ?? .name
  {
    didSet {
      #if !ATOMHOP_CHECKS
        UserDefaults.standard.set(order.rawValue, forKey: "serverOrder")
      #endif
    }
  }
  @Published var descending = UserDefaults.standard.bool(forKey: "serverDescending") {
    didSet {
      #if !ATOMHOP_CHECKS
        UserDefaults.standard.set(descending, forKey: "serverDescending")
      #endif
    }
  }
  func reading(_ id: String, in group: String?) -> Reading? {
    let active: RouteState?
    if let group {
      active = routes[group]
    } else {
      active =
        routes["system"]?.node == id
        ? routes["system"] : routes.keys.sorted().compactMap { routes[$0] }.first { $0.node == id }
    }
    if active?.verified == true, active?.node == id {
      return readings[id]?[active?.ingress ?? "ordinary"]
        ?? active?.ms.map { Reading(at: 0, ms: $0) }
    }
    return readings[id]?["ordinary"]
  }
  func ordered(_ list: [Server], in group: String?) -> [Server] {
    let byDelay = order == .latency
    let values: [String: Int] =
      byDelay
      ? Dictionary(
        uniqueKeysWithValues: list.compactMap { server in
          reading(server.id, in: group)?.ms.map { (server.id, $0) }
        }) : [:]
    return list.sorted { a, b in
      if byDelay {
        switch (values[a.id], values[b.id]) {
        case (.some(let x), .some(let y)) where x != y: return descending ? x > y : x < y
        case (.some, .none): return true
        case (.none, .some): return false
        default: break
        }
      }
      let names = a.name.localizedStandardCompare(b.name)
      if names != .orderedSame {
        return names == (descending && !byDelay ? .orderedDescending : .orderedAscending)
      }
      let sources = a.source.localizedStandardCompare(b.source)
      return sources == .orderedSame ? a.id < b.id : sources == .orderedAscending
    }
  }
  @Published var visible = true
  var onState: ((Bool, String) -> Void)?
  var onQuit: (() -> Void)?
  private var timer: Timer?
  private var polling = false
  private var previous: TimeInterval?
  private var closing = false
  private let core = Workspace()
  var empty: [String] { groups.filter { $0.value.isEmpty }.keys.sorted { title($0) < title($1) } }
  var owners: [Agent] {
    let missing = groups.keys.filter { id in id != "system" && !agents.contains { $0.id == id } }
    return agents
      + missing.sorted().map {
        Agent(
          id: $0, title: $0, icon: "questionmark.square.dashed", targets: [],
          scope: "Missing application")
      }
  }
  func title(_ id: String) -> String {
    id == "system" ? t("System Route") : agents.first { $0.id == id }?.title ?? id
  }
  func assigned(_ server: Server) -> [String] {
    groups.filter { $0.value.contains(server.id) }.keys.map(title).sorted()
  }
  func follows(_ id: String) -> Bool { id != "system" && groups[id] == nil }
  func indicator(_ id: String) -> RouteIndicator {
    if follows(id) { return .inherited }
    guard running else { return .stopped }
    if owners.contains(where: { $0.id == id && $0.missing }) { return .missing }
    guard groups[id]?.isEmpty == false else { return .unavailable }
    guard let route = routes[id] else { return .checking }
    if route.verified && route.online { return .ready }
    if route.reason == "starting" && route.online { return .checking }
    return .unavailable
  }
  var effective: String { follows(page) ? "system" : page }
  var current: RouteState? { routes[effective] }
  var active: Server? { servers.first { $0.id == current?.node } }
  func refreshProvider() {
    guard let bundle = Bundle(path: "/Applications/ProxyBridge.app"),
      bundle.bundleIdentifier == "com.interceptsuite.ProxyBridge",
      let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    else {
      providerReady = false
      return
    }
    providerReady = ah_provider_supported(version)
    if providerReady && waitingForInstaller && !busy && !closing { authorize() }
  }
  func load(state: URL = Core.bundled.state, resources: URL? = nil, discover: Bool = true) {
    scanInstalled = discover
    refreshProvider()
    busy = true
    Task {
      defer { busy = false }
      do {
        let path = resources ?? Bundle.main.resourceURL!.appendingPathComponent("Coverage")
        let response = try await core.open(state, resources: path, updates: resources == nil)
        if response.authorized && (providerReady || !discover) { await unlock(response) }
      } catch { report(error) }
    }
  }
  private func unlock(_ response: Response) async {
    guard response.authorized, !closing else { return }
    if scanInstalled {
      agents = await Task.detached(priority: .userInitiated) { Agent.discover() }.value
    }
    apply(response)
    ready = true
  }
  func decline() {
    guard !ready else { return }
    waitingForInstaller = false
    onDecline?(nil)
  }
  func authorize() {
    guard !ready, !busy, !closing else { return }
    waitingForInstaller = false
    refreshProvider()
    if !providerReady {
      install()
      return
    }
    busy = true
    checkingAccess = true
    Task {
      defer {
        busy = false
        checkingAccess = false
      }
      do {
        let result = try await core.call(["op": "authorize", "consent": true])
        guard result.authorized && result.warp == true else {
          throw CoreError("Approval was not confirmed.")
        }
        await unlock(result)
      } catch {
        report(error)
        onDecline?(message)
      }
    }
  }
  func apply(_ r: Response, at now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
    if let yaml = r.overwrite { overwrite = yaml }
    if let count = r.ruleCount { ruleCount = count }
    if let s = r.servers { servers = s }
    if let g = r.groups { groups = g }
    if let l = r.level { coverage = l }
    if let reason = r.warning { message = reason }
    if let report = r.report { notice = report }
    if let last = previous, now - last > 0.2, now - last < 4 {
      var samples = [String: Rates]()
      for (id, v) in r.routes {
        guard let old = routes[id], v.downloaded >= old.downloaded, v.uploaded >= old.uploaded
        else { continue }
        samples[id] = Rates(
          down: Double(v.downloaded - old.downloaded) / (now - last),
          up: Double(v.uploaded - old.uploaded) / (now - last))
      }
      rates = samples
    } else {
      rates = [:]
    }
    previous = r.running ? now : nil
    running = r.running
    routes = r.routes
    readings = r.readings ?? [:]
    onState?(running, t(running ? "Running" : "Stopped"))
    if !running {
      timer?.invalidate()
      timer = nil
    } else if timer == nil {
      timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
        Task { @MainActor in self?.poll() }
      }
    }
  }
  private func poll() {
    guard running, !polling, !busy, !closing else { return }
    polling = true
    Task {
      defer { polling = false }
      do {
        let response = try await core.call(["op": visible ? "status" : "health"])
        if !busy && (visible || !response.running) { apply(response) }
      } catch { report(error) }
    }
  }
  func report(_ error: Error) {
    message =
      (error as? CoreError)?.message
      ?? "Could not apply the change. Check your files and permissions."
  }
  func send(_ command: [String: Any], data: Data = Data(), undo: Move? = nil) {
    guard ready, !busy, !closing else { return }
    busy = true
    message = nil
    notice = nil
    Task {
      defer { busy = false }
      do {
        let r = try await core.call(command, data: data)
        apply(r)
        lastMove = undo
        if page != "settings" && page != "system" && !owners.contains(where: { $0.id == page }) {
          page = "system"
        }
      } catch {
        report(error)
        if let r = try? await core.call(["op": "read"]) { apply(r) }
      }
    }
  }
  func checkOverwrite(_ text: String) async throws -> [Int] {
    guard ready, !closing else { throw CoreError("The workspace is unavailable.") }
    guard text.utf8.count <= 128 * 1024 else { throw CoreError("Keep the overwrite under 128 KiB.") }
    let checked = try await core.call(["op": "checkOverwrite"], data: Data(text.utf8))
    return checked.ignored ?? []
  }

  func submitOverwrite(_ text: String, confirmed: Bool) async throws -> [Int] {
    guard ready, !busy, !closing else { throw CoreError("The workspace is unavailable.") }
    busy = true
    defer { busy = false }
    let ignored = try await checkOverwrite(text)
    if !confirmed && !ignored.isEmpty { return ignored }
    guard !closing else { throw CoreError("The workspace is unavailable.") }
    let response = try await core.call(["op": "overwrite"], data: Data(text.utf8))
    message = nil
    apply(response)
    return []
  }

  func move(_ id: String, group: String, enabled: Bool) {
    guard servers.contains(where: { $0.id == id }),
      group == "system" || owners.contains(where: { $0.id == group })
    else { return }
    var ids = groups[group] ?? []
    guard ids.contains(id) != enabled else { return }
    if group == "com.microsoft.VSCode" && enabled && follows(group) {
      proposedHost = (group, id)
      sheet = .host
      return
    }
    if enabled { ids.append(id) } else { ids.removeAll { $0 == id } }
    set(group, ids)
  }
  func set(_ group: String, _ ids: [String]?, allowUndo: Bool = true) {
    let move = allowUndo ? Move(group: group, before: groups[group]) : nil
    send(["op": "group", "group": group, "members": ids as Any? ?? NSNull()], undo: move)
  }
  func undo() { if let m = lastMove { set(m.group, m.before, allowUndo: false) } }
  func toggle() {
    guard ready, !busy else { return }
    if running {
      send(["op": "stop"])
      return
    }
    if !empty.isEmpty {
      sheet = .empty
      return
    }
    if let missing = owners.first(where: \.missing) {
      page = missing.id
      message = "Reinstall this application or choose Use System Route."
      return
    }
    refreshProvider()
    guard providerReady else {
      ready = false
      return
    }
    let targets = Dictionary(uniqueKeysWithValues: agents.map { ($0.id, $0.targets) })
    send(["op": "start", "owners": targets])
  }
  func install() {
    busy = true
    Task {
      defer { busy = false }
      do {
        let file = try await Provider.installer()
        waitingForInstaller = true
        guard NSWorkspace.shared.open(file) else {
          throw CoreError("Could not open the installer.")
        }
      } catch {
        waitingForInstaller = false
        report(error)
        onDecline?(message)
      }
    }
  }
  func quit() {
    closing = true
    timer?.invalidate()
    message = nil
    Task {
      do { try await core.close() } catch { report(error) }
      onQuit?()
    }
  }
}
