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
      ("existing network client", "已有网络客户端在运行。请使用显式代理，或在独立的 Mac 上启用应用接管。"),
      ("system proxy", "检测到其他系统代理。请保留现有网络，关闭应用接管后再试。"),
      ("install the official", "应用接管需要官方 ProxyBridge。请在设置中查看安装方式。"),
      ("unexpected ProxyBridge signature", "接管组件签名不符合要求。请检查官方安装包。"),
      ("4.3 or newer", "接管组件需要 ProxyBridge 4.3 或更高的 4.x 版本。"),
      ("mixed listener", "本机端口已被占用。请在设置中更换端口。"),
      ("protected application", "这个应用负责网络或系统管理，无法加入接管列表。"),
      ("duplicate application", "该应用已添加。"),
      ("application identifier", "请填写单个应用标识符或可执行文件名，不支持通配符和路径。"),
      ("subscription URL", "请输入一行完整的 HTTPS 订阅地址。"),
      ("subscription refused", "服务器拒绝访问或要求跳转。请使用订阅的最终 HTTPS 地址。"),
      ("subscription", "订阅读取失败。请核对地址、网络和 YAML 内容。"),
      ("4 MiB", "配置太大，文件最多为 4 MiB。"),
      ("duplicate proxy", "节点存在重名。请在源文件中修改后再导入。"),
      ("instance holds", "此配置已有实例在运行。请从原窗口停止它。"),
      ("cleanup", "无法确认接管规则已清理。请先检查 ProxyBridge 和系统网络设置。"),
      ("ProxyBridge", "接管组件未能就绪。请检查首次授权或其他网络客户端。"),
      ("WARP", "WARP 暂不可用。请检查设备状态或先使用普通入口。"),
    ]
    if let issue = known.first(where: { s.contains($0.0) }) { return CoreError(issue.1) }
    switch code {
    case 2: return CoreError("没有可用节点或配置格式不正确。请使用含 proxies 列表的 YAML。")
    case 3: return CoreError("当前版本不支持该操作。")
    case 4: return CoreError("权限不足。请检查配置目录与系统授权。")
    case 5: return CoreError("新连接验证失败，已保留上一条可用线路。")
    case 6: return CoreError("无法独占实例或端口，请检查是否已有服务在运行。")
    default: return CoreError("操作未完成。请检查配置和当前网络连接。")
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
  static let version = "0.1.0-alpha.4"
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
      guard p.terminationReason == .exit else { throw CoreError("操作超时，请检查网络后重试。") }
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
    guard p.schema == 1 && !p.nodes.isEmpty else { throw CoreError("请使用配套版本的 AtomHop。") }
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
        throw CoreError("请选择不超过 4 MiB 的 YAML 文件。")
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
        problem = CoreError("状态数据不完整，请检查应用版本。")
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
