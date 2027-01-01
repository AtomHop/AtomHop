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
  var arguments: [String] {
    var args = ["--mixed-port", String(port), "--warp-mode", warp]
    for app in applications { args.append("--app=" + app) }
    if let seconds = trial, !applications.isEmpty { args += ["--trial-seconds", String(seconds)] }
    return args
  }
}

enum Source {
  case yaml(Data)
  case subscription(String)
  case reuse
}

struct Core: Sendable {
  static let version = "0.1.0-alpha.5"
  let executable: URL
  let state: URL
  static var bundled: Core {
    Core(
      executable: Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/atomhop"),
      state: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
        "Library/Application Support/AtomHop/State"))
  }
  var profileFile: URL { state.appendingPathComponent("profile.json") }
  var hasWarpDevice: Bool {
    FileManager.default.fileExists(atPath: state.appendingPathComponent("warp-device.json").path)
  }
  var hasProfile: Bool { FileManager.default.fileExists(atPath: profileFile.path) }

  func process(_ args: [String]) -> Process {
    let p = Process()
    p.executableURL = executable
    p.arguments = ["--state-dir", state.path] + args
    p.environment = ProcessInfo.processInfo.environment.filter {
      ["HOME", "USER", "LOGNAME", "LANG", "TMPDIR"].contains($0.key)
    }
    .merging(["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "TOKIO_WORKER_THREADS": "2"]) { _, v in v }
    p.standardInput = FileHandle.nullDevice
    return p
  }
  func request(_ args: [String], input: Data? = nil, timeout: TimeInterval = 30) async throws
    -> Data
  {
    try await Task.detached(priority: .userInitiated) {
      let p = self.process(args)
      let out = Pipe()
      let err = Pipe()
      let payload = Pipe()
      p.standardOutput = out
      p.standardError = err
      if input != nil { p.standardInput = payload }
      try p.run()
      let timer = DispatchWorkItem { [weak p] in
        if let p, p.isRunning { p.terminate() }
      }
      DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
      defer { timer.cancel() }
      // Drain stderr independently. Large lists and failed imports can
      // fill either pipe before the child closes the other.
      let errors = Task.detached { err.fileHandleForReading.readDataToEndOfFile() }
      if let input {
        DispatchQueue.global().async {
          try? payload.fileHandleForWriting.write(contentsOf: input)
          try? payload.fileHandleForWriting.close()
        }
      }
      let data = out.fileHandleForReading.readDataToEndOfFile()
      p.waitUntilExit()
      let message = await errors.value
      guard p.terminationReason == .exit else {
        throw CoreError("The request timed out. Check your connection and try again.")
      }
      guard p.terminationStatus == 0 else {
        throw CoreError.report(p.terminationStatus, detail: message)
      }
      return data
    }.value
  }
  static func decoder() -> JSONDecoder {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return decoder
  }
  func readProfile(_ data: Data) throws -> Profile {
    let p = try Core.decoder().decode(Profile.self, from: data)
    guard p.schema == 1 && !p.nodes.isEmpty else {
      throw CoreError("Use the matching version of the AtomHop CLI.")
    }
    return p
  }
  func load() async throws -> Profile {
    try readProfile(await request(["profile"]))
  }
  func update(_ source: Source, _ settings: Preferences) async throws -> Profile {
    var args = ["import"] + settings.arguments
    let input: Data?
    switch source {
    case .yaml(let bytes):
      guard !bytes.isEmpty && bytes.count <= 4 * 1024 * 1024 else {
        throw CoreError("Choose a YAML file up to 4 MiB.")
      }
      input = bytes
    case .subscription(let link):
      args.append("--url-stdin")
      input = Data(link.utf8)
    case .reuse:
      args.append("--reuse")
      input = nil
    }
    return try readProfile(await request(args, input: input))
  }
  func select(_ name: String, warp: Bool) async throws {
    _ = try await request(["use"] + (warp ? ["--warp"] : []) + ["--", name], timeout: 70)
  }
}

// Only the GUI's child inherits the read end. Dropping this writer also
// tears down a session when the desktop app exits unexpectedly.
@MainActor final class Service {
  let id = UUID()
  private let task: Process
  private let lease = Pipe()
  private let status = Pipe()
  private let errors = Pipe()
  private var stopped = false

  init(core: Core, consent: Bool) {
    task = core.process(
      ["run", "--watch-stdin", "--events"] + (consent ? ["--accept-warp-terms"] : []))
  }

  func start(
    event: @escaping @MainActor (Snapshot) -> Void,
    finish: @escaping @MainActor (CoreError?) -> Void
  ) throws {
    task.standardInput = lease
    task.standardOutput = status
    task.standardError = errors
    try task.run()
    let task = self.task
    let reader = status.fileHandleForReading
    let problems = errors.fileHandleForReading
    let errors = Task.detached { problems.readDataToEndOfFile() }
    Task.detached(priority: .userInitiated) {
      let decoder = Core.decoder()
      var pending = Data()
      var invalid = false
      while true {
        let block = reader.availableData
        if block.isEmpty { break }
        pending.append(block)
        if pending.count > 512 * 1024 {
          invalid = true
          break
        }
        while let end = pending.firstIndex(of: 10) {
          let row = pending[..<end]
          guard let item = try? decoder.decode(Snapshot.self, from: row),
            item.schema == 1, item.version == Core.version
          else {
            invalid = true
            break
          }
          pending.removeSubrange(...end)
          await event(item)
        }
        if invalid { break }
      }
      if invalid && task.isRunning { task.terminate() }
      task.waitUntilExit()
      let detail = await errors.value
      let problem: CoreError?
      if invalid {
        problem = CoreError("Incomplete status data. Check the app and CLI versions.")
      } else if task.terminationReason != .exit || task.terminationStatus != 0 {
        problem = CoreError.report(task.terminationStatus, detail: detail)
      } else {
        problem = nil
      }
      await finish(problem)
    }
  }

  func stop() {
    guard !stopped else { return }
    stopped = true
    try? lease.fileHandleForWriting.close()
    let task = self.task
    DispatchQueue.main.asyncAfter(deadline: .now() + 19) {
      if task.isRunning { task.terminate() }
    }
  }
}
