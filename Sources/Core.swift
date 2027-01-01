import Foundation

struct Node: Codable, Identifiable, Hashable {
  let name: String
  let protocolName: String
  var id: String { name }
  enum CodingKeys: String, CodingKey {
    case name
    case protocolName = "protocol"
  }
}

struct Profile: Decodable, Equatable {
  struct Scope: Decodable, Equatable {
    let applications: [String]
    let trialSeconds: Int?
  }
  let schema: Int
  let nodes: [Node]
  let mixedPort: Int
  let warpMode: String
  let capture: Scope
  let skipped: Int
}

struct Snapshot: Decodable {
  struct Scope: Decodable {
    let phase: String
    let requested: Bool
    let attached: Bool
    let verified: Bool
  }
  struct Warp: Decodable {
    let state: String
    let identityReady: Bool
    let inUse: Bool
    let healthyCandidates: Int
  }
  struct Traffic: Decodable {
    let uploaded: UInt64
    let downloaded: UInt64
    let activeTcp: Int
  }
  struct Connections: Decodable {
    let explicit: Int
    let udp: Int
    let rejected: Int
  }
  let schema: Int
  let version: String
  let service: String
  let online: Bool
  let mixedPort: Int
  let selection: String
  let node: String?
  let ingress: String?
  let proxyState: String
  let switchReason: String
  let lastProbeMs: Int?
  let healthy: Int
  let warp: Warp
  let capture: Scope
  let traffic: Traffic
  let connections: Connections

  var routed: Bool { online && proxyState == "verified" && node != nil }
  var ready: Bool { routed && (!capture.requested || capture.attached) }
}

struct CoreError: LocalizedError {
  var message: String
  var errorDescription: String? { message }
  init(_ message: String) { self.message = message }

  // Never include the provider transcript, original URL or payload in errors.
  static func report(_ code: Int32, detail: Data) -> CoreError {
    let s = String(decoding: detail.prefix(4096), as: UTF8.self)
    let known: [(String, String)] = [
      (
        "existing network client",
        "Another network client is running. Use the explicit proxy or set up app routing on a separate Mac."
      ),
      (
        "system proxy",
        "A system proxy is already active. Turn off app routing to keep your current connection."
      ),
      (
        "install the official",
        "App routing requires ProxyBridge. Open Settings for installation instructions."
      ),
      (
        "unexpected ProxyBridge signature",
        "ProxyBridge failed signature verification. Check the official installer."
      ),
      (
        "4.3 or newer",
        "Install the official ProxyBridge CLI, version 4.3 or later in the 4.x series."
      ),
      ("mixed listener", "This port is already in use. Choose another port in Settings."),
      ("protected application", "This app manages system or network access and cannot be routed."),
      ("duplicate application", "This app is already on the list."),
      (
        "application identifier",
        "Enter one bundle ID or executable name without wildcards or paths."
      ),
      ("subscription URL", "Enter one complete HTTPS subscription URL on a single line."),
      (
        "subscription refused",
        "Access was denied or the server requested a redirect. Enter the final HTTPS URL."
      ),
      (
        "subscription",
        "Could not read the subscription. Check the URL, your connection and the YAML file."
      ),
      ("4 MiB", "The configuration exceeds the 4 MiB limit."),
      ("duplicate proxy", "Give each node a unique name in the source file, then import it again."),
      ("instance holds", "This profile is already running. Stop it from the original window."),
      (
        "cleanup",
        "Could not confirm that app rules were removed. Check ProxyBridge and macOS network settings."
      ),
      (
        "ProxyBridge",
        "ProxyBridge could not start. Check macOS approvals and other network clients."
      ),
      ("WARP", "WARP is unavailable. Check the device status or use regular ingress."),
    ]
    if let issue = known.first(where: { s.contains($0.0) }) { return CoreError(issue.1) }
    switch code {
    case 2: return CoreError("No usable nodes found. Choose a valid YAML file with a proxies list.")
    case 3: return CoreError("This version does not support that action.")
    case 4:
      return CoreError("Permission denied. Check the profile directory and system permissions.")
    case 5:
      return CoreError(
        "The new connection failed verification. The previous route is still active.")
    case 6:
      return CoreError("Could not reserve the instance or port. Check for another running service.")
    default: return CoreError("Check your configuration and network connection, then try again.")
    }
  }
}

struct Preferences: Equatable {
  var port = 17897
  var warp = "off"
  var applications: [String] = []
  var trial: Int?
  init() {}
  init(_ profile: Profile) {
    port = profile.mixedPort
    warp = profile.warpMode
    applications = profile.capture.applications
    trial = profile.capture.trialSeconds
  }
}

enum Source {
  case yaml(Data)
  case subscription(String)
  case reuse
}

// Copy each Rust reply before releasing it. Only whitelisted error categories
// can appear on screen. The bytes passed to an import never leave this call.
private func consume(_ reply: AHReply) throws -> Data {
  defer { ah_release(reply) }
  let body = reply.text.map { Data(bytes: $0, count: strlen($0)) } ?? Data()
  guard reply.code == 0 else { throw CoreError.report(reply.code, detail: body) }
  return body
}

// Session reads can block for the lifetime of an idle connection. Keep them
// off the main actor and Swift's cooperative task pool.
private func worker<T: Sendable>(_ job: @escaping @Sendable () throws -> T) async throws -> T {
  try await withCheckedThrowingContinuation { resume in
    DispatchQueue.global(qos: .userInitiated).async {
      resume.resume(with: Result { try job() })
    }
  }
}

struct Core: Sendable {
  static let version = String(cString: ah_version())
  let state: URL
  static var bundled: Core {
    Core(state: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
      "Library/Application Support/AtomHop/State"))
  }
  var profileFile: URL { state.appendingPathComponent("profile.json") }
  var hasWarpDevice: Bool {
    FileManager.default.fileExists(atPath: state.appendingPathComponent("warp-device.json").path)
  }
  var hasProfile: Bool { FileManager.default.fileExists(atPath: profileFile.path) }

  static func decoder() -> JSONDecoder {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return decoder
  }

  private func readProfile(_ data: Data) throws -> Profile {
    let profile = try Core.decoder().decode(Profile.self, from: data)
    guard profile.schema == 1 && !profile.nodes.isEmpty else {
      throw CoreError("Could not read this AtomHop profile.")
    }
    return profile
  }

  func load() async throws -> Profile {
    try await worker { try readProfile(consume(ah_profile(state.path))) }
  }

  private struct Options: Encodable {
    var subscription = false
    var reuse = false
    let mixedPort: Int
    let warpMode: String
    let apps: [String]
    let trialSeconds: Int?
  }

  func update(_ source: Source, _ settings: Preferences) async throws -> Profile {
    var opts = Options(
      mixedPort: settings.port, warpMode: settings.warp, apps: settings.applications,
      trialSeconds: settings.applications.isEmpty ? nil : settings.trial)
    let data: Data
    switch source {
    case .yaml(let input):
      guard !input.isEmpty && input.count <= 4 * 1024 * 1024 else {
        throw CoreError("Choose a YAML file up to 4 MiB.")
      }
      data = input
    case .subscription(let url):
      opts.subscription = true
      data = Data(url.utf8)
    case .reuse:
      opts.reuse = true
      data = Data()
    }
    let encoder = JSONEncoder()
    encoder.keyEncodingStrategy = .convertToSnakeCase
    let options = String(decoding: try encoder.encode(opts), as: UTF8.self)
    return try await worker {
      try data.withUnsafeBytes { input in
        let ptr = input.bindMemory(to: UInt8.self).baseAddress
        return try readProfile(consume(ah_import(state.path, options, ptr, input.count)))
      }
    }
  }
}

// Rust synchronizes the session. Each pending operation retains this object,
// so a stale selection cannot target a new session or outlive its own handle.
private final class NativeSession: @unchecked Sendable {
  private let handle: OpaquePointer
  init(_ core: Core, consent: Bool) throws {
    var session: OpaquePointer?
    _ = try consume(ah_start(core.state.path, consent, &session))
    guard let session else { throw CoreError("Could not create a network session.") }
    handle = session
  }

  deinit { ah_destroy(handle) }

  func next() async throws -> Data {
    try await worker { [self] in try consume(ah_next(handle)) }
  }

  func select(_ name: String, warp: Bool) async throws {
    guard !name.utf8.contains(0) else { throw CoreError("Invalid route name.") }
    _ = try await worker { [self] in try consume(ah_select(handle, name, warp)) }
  }

  func stop() { ah_stop(handle) }
}

@MainActor final class Service {
  let id = UUID()
  private let core: Core
  private let consent: Bool
  private var session: NativeSession?

  init(core: Core, consent: Bool) {
    self.core = core
    self.consent = consent
  }

  func start(
    event: @escaping @MainActor (Snapshot) -> Void,
    finish: @escaping @MainActor (CoreError?) -> Void
  ) throws {
    let active = try NativeSession(core, consent: consent)
    session = active
    Task {
      let decoder = Core.decoder()
      var invalid = false
      do {
        while true {
          let row = try await active.next()
          if row.isEmpty { break }
          guard !invalid, row.count <= 512 * 1024,
            let item = try? decoder.decode(Snapshot.self, from: row),
            item.schema == 1, item.version == Core.version
          else {
            invalid = true
            active.stop()
            continue
          }
          event(item)
        }
        finish(invalid ? CoreError("Incomplete status data from the network engine.") : nil)
      } catch {
        finish(error as? CoreError ?? CoreError("Could not finish the network session."))
      }
    }
  }

  func select(_ name: String, warp: Bool) async throws {
    guard let session else { throw CoreError("Start the proxy before choosing a route.") }
    try await session.select(name, warp: warp)
  }

  func stop() { session?.stop() }
}
