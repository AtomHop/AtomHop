import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum Page: String, CaseIterable, Identifiable {
  case overview = "网络概览"
  case routes = "代理线路"
  case applications = "应用接管"
  case settings = "设置"
  var id: String { rawValue }
  var icon: String {
    switch self {
    case .overview: return "square.grid.2x2"
    case .routes: return "arrow.triangle.branch"
    case .applications: return "square.stack.3d.up"
    case .settings: return "gearshape"
    }
  }
}
enum Panel: String, Identifiable {
  case subscription, application, terms, enable, install
  var id: String { rawValue }
}

struct History {
  private var previous: Snapshot.Traffic?
  private var tick: TimeInterval?
  private(set) var down: [Double] = []
  private(set) var up: [Double] = []
  mutating func sample(_ t: Snapshot.Traffic, at time: TimeInterval) {
    defer {
      previous = t
      tick = time
    }
    guard let p = previous, let when = tick, time > when else { return }
    let elapsed = max(0.25, time - when)
    func rate(_ new: UInt64, _ old: UInt64) -> Double {
      new >= old ? Double(new - old) / elapsed : 0
    }
    down.append(rate(t.downloaded, p.downloaded))
    up.append(rate(t.uploaded, p.uploaded))
    down = Array(down.suffix(32))
    up = Array(up.suffix(32))
  }
  static func display(_ rate: Double?) -> String {
    guard let n = rate, n.isFinite, n > 0 else { return "0 B/s" }
    if n < 1024 { return "\(Int(n)) B/s" }
    if n < 1_048_576 { return String(format: "%.0f KB/s", n / 1024) }
    return String(format: "%.2f MB/s", n / 1_048_576)
  }
}

@MainActor final class Model: ObservableObject {
  enum Stage { case stopped, checking, starting, active, stopping }
  let core: Core
  @Published var profile: Profile?
  @Published var snapshot: Snapshot?
  @Published var stage = Stage.stopped
  @Published var page = Page.overview
  @Published var panel: Panel?
  @Published var message: String?
  @Published var busy = false
  @Published var history = History()
  @Published var search = ""
  @Published var providerVersion: String?
  @Published var installing = false
  @Published var appearance = 0 {
    didSet {
      NSApp.appearance =
        appearance == 0 ? nil : NSAppearance(named: appearance == 1 ? .aqua : .darkAqua)
    }
  }
  private var service: Service?
  private var timer: Timer?
  private var consent = false
  private var intendedWarp = "off"
  private var closing = false
  private var attempt = UUID()
  private var selectionEpoch = 0
  var onState: ((Bool, String) -> Void)?
  var showWindow: ((Page) -> Void)?
  var onQuit: (() -> Void)?

  init(core: Core) { self.core = core }
  var running: Bool { stage != .stopped }
  var canEdit: Bool { !running && !busy && !installing }
  var lit: Bool { stage == .active && snapshot?.ready == true }
  var settings: Preferences { profile.map { Preferences($0) } ?? Preferences() }
  var port: Int { settings.port }
  var status: String {
    switch stage {
    case .stopped: return "已停止"
    case .checking: return "检查中"
    case .starting: return "连接中"
    case .stopping: return "停止中"
    case .active:
      guard let s = snapshot else { return "连接中" }
      if !s.online { return "离线" }
      if !s.routed { return "等待可用线路" }
      if !s.ready { return "等待接管" }
      return "运行中"
    }
  }
  var path: String { snapshot?.warp.inUse == true ? "WARP 入口" : "普通入口" }
  var latency: String { snapshot?.lastProbeMs.map { "\($0) ms" } ?? "—" }
  var current: String { snapshot?.node ?? (running ? "验证中" : "未连接") }
  var caption: String {
    guard let s = snapshot else {
      return settings.applications.isEmpty ? "显式代理" : "已选 \(settings.applications.count) 个应用"
    }
    if !s.online { return "网络中断，正在等待恢复" }
    if !s.routed { return "尚无可用线路，公网请求暂时拒绝" }
    if s.capture.requested && !s.capture.attached { return "首次连接请在系统设置中允许 ProxyBridge" }
    return s.capture.attached ? "应用规则已加载 · \(path)" : "显式代理 · \(path)"
  }
  var filtered: [Node] {
    let nodes = profile?.nodes ?? []
    return search.isEmpty
      ? nodes
      : nodes.filter {
        $0.name.localizedCaseInsensitiveContains(search)
          || $0.protocolName.localizedCaseInsensitiveContains(search)
      }
  }
  var providerReady: Bool {
    guard let version = providerVersion else { return false }
    let parts = version.split(separator: ".")
    return parts.count >= 2 && parts[0] == "4" && (Int(parts[1]) ?? 0) >= 3
  }
  func refreshProvider() {
    let plist = URL(fileURLWithPath: "/Applications/ProxyBridge.app/Contents/Info.plist")
    guard let data = try? Data(contentsOf: plist),
      let values = try? PropertyListSerialization.propertyList(from: data, format: nil)
        as? [String: Any],
      values["CFBundleIdentifier"] as? String == "com.interceptsuite.ProxyBridge"
    else {
      providerVersion = nil
      return
    }
    providerVersion = values["CFBundleShortVersionString"] as? String
  }
  func load() {
    refreshProvider()
    if !core.hasProfile { return }
    busy = true
    Task {
      defer { busy = false }
      do { profile = try await core.load() } catch { report(error) }
    }
  }

  func report(_ error: Error) {
    message = (error as? CoreError)?.message ?? "操作未完成。请检查文件权限和应用版本。"
  }
  func importFile() {
    guard canEdit else { return }
    let picker = NSOpenPanel()
    picker.allowedContentTypes = [.yaml, .json]
    picker.canChooseDirectories = false
    picker.prompt = "导入节点"
    guard picker.runModal() == .OK, let file = picker.url else { return }
    do {
      let meta = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
      guard meta.isRegularFile == true, (meta.fileSize ?? 0) <= 4 * 1024 * 1024 else {
        throw CoreError("请选择不超过 4 MiB 的本地 YAML 文件。")
      }
      try updateFile(file)
    } catch { report(error) }
  }
  private func updateFile(_ file: URL) throws {
    let handle = try FileHandle(forReadingFrom: file)
    defer { try? handle.close() }
    let bytes = try handle.read(upToCount: 4 * 1024 * 1024 + 1) ?? Data()
    update(.yaml(bytes))
  }
  func update(_ source: Source, prefs: Preferences? = nil) {
    guard canEdit else { return }
    let next = prefs ?? settings
    busy = true
    message = nil
    Task {
      defer { busy = false }
      do {
        let previous = profile
        let saved = try await core.update(source, next)
        profile = saved
        if previous == nil { page = .overview }
        if saved.skipped > 0 {
          message = "已保存 \(saved.nodes.count) 个节点，跳过 \(saved.skipped) 个不兼容的条目。"
        }
      } catch { report(error) }
    }
  }
  func select(_ name: String, warp: Bool = false) {
    guard !busy, stage == .active else { return }
    selectionEpoch += 1
    let epoch = selectionEpoch
    busy = true
    message = nil
    Task {
      defer { if selectionEpoch == epoch { busy = false } }
      do { try await core.select(name, warp: warp) } catch {
        if selectionEpoch == epoch { report(error) }
      }
    }
  }

  func pickApp() {
    guard canEdit else { return }
    let picker = NSOpenPanel()
    picker.allowedContentTypes = [.applicationBundle]
    picker.directoryURL = URL(fileURLWithPath: "/Applications")
    picker.allowsMultipleSelection = false
    picker.prompt = "添加应用"
    guard picker.runModal() == .OK, let url = picker.url else { return }
    guard let id = Bundle(url: url)?.bundleIdentifier else {
      message = "无法读取应用标识符，请改用进程名。"
      return
    }
    addApp(id)
  }
  func addApp(_ name: String) {
    guard canEdit else { return }
    var next = settings
    let id = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !id.isEmpty && next.applications.count < 32 else {
      message = "请选择 1 到 32 个目标。"
      return
    }
    guard !next.applications.contains(where: { $0.caseInsensitiveCompare(id) == .orderedSame })
    else {
      message = "该应用已在列表中。"
      return
    }
    if next.applications.isEmpty { next.trial = 30 }
    next.applications.append(id)
    update(.reuse, prefs: next)
  }
  func removeApp(_ id: String) {
    var next = settings
    next.applications.removeAll { $0 == id }
    if next.applications.isEmpty { next.trial = nil }
    update(.reuse, prefs: next)
  }
  func changeWarp(_ mode: String) {
    guard canEdit, profile != nil else { return }
    intendedWarp = mode
    if mode == "off" { setWarp(consented: false) } else { panel = .terms }
  }
  func setWarp(consented: Bool) {
    guard intendedWarp == "off" || consented else { return }
    consent = consented
    var next = settings
    next.warp = intendedWarp
    update(.reuse, prefs: next)
  }
  func toggle() {
    if running {
      stop()
      return
    }
    guard canEdit, profile != nil else {
      showWindow?(.overview)
      return
    }
    refreshProvider()
    if settings.warp == "auto" && !consent && !core.hasWarpDevice {
      showWindow?(.settings)
      changeWarp("auto")
      return
    }
    if !settings.applications.isEmpty {
      showWindow?(.applications)
      panel = providerReady ? .enable : .install
      return
    }
    start()
  }

  func start(confirmedApps: Bool = false) {
    guard !closing, canEdit, let profile else { return }
    guard settings.applications.isEmpty || confirmedApps else { return }
    stage = .checking
    let token = UUID()
    attempt = token
    message = nil
    Task { [self] in
      do {
        // The CLI checks the provider and binds the port once, under its instance lock.
        // Ignore a queued start if the user already stopped or restarted.
        guard token == attempt && stage == .checking && !closing else { return }
        let saved = try await core.load()
        guard token == attempt && stage == .checking && !closing else { return }
        guard saved.nodes == profile.nodes && Preferences(saved) == Preferences(profile) else {
          self.profile = saved
          throw CoreError("服务配置已变更，请核对应用和端口后再启动。")
        }
        let runner = Service(core: core, consent: consent && settings.warp != "off")
        let owner = runner.id
        service = runner
        stage = .starting
        history = History()
        try runner.start(
          event: { [weak self] value in
            guard let self, service?.id == owner, stage != .stopping else { return }
            snapshot = value
            stage = .active
            onState?(lit, status)
          },
          finish: { [weak self] problem in
            guard let self, service?.id == owner else { return }
            self.ended(problem)
          })
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
          Task { @MainActor in
            guard let self, let sample = self.snapshot?.traffic else { return }
            self.history.sample(sample, at: ProcessInfo.processInfo.systemUptime)
          }
        }
      } catch { if token == attempt && (stage == .checking || stage == .starting) { ended(error) } }
    }
  }
  func stop() {
    guard running, stage != .stopping else { return }
    selectionEpoch += 1
    busy = false
    if let service {
      stage = .stopping
      onState?(false, status)
      service.stop()
    } else {
      ended(nil)
    }
  }
  private func ended(_ error: Error?) {
    let stageBeforeExit = stage
    attempt = UUID()
    timer?.invalidate()
    timer = nil
    service = nil
    snapshot = nil
    history = History()
    selectionEpoch += 1
    busy = false
    stage = .stopped
    onState?(false, status)
    if let error {
      report(error)
    } else if !closing && settings.trial != nil && stageBeforeExit == .active {
      message = "本次应用接管已结束，代理已停止。"
    }
    if closing { onQuit?() }
  }
  func quit() {
    closing = true
    message = nil
    if running { stop() } else { onQuit?() }
  }

  func copyEndpoint() {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString("socks5h://127.0.0.1:\(port)", forType: .string)
  }
  func getProvider() {
    guard !running && !installing else { return }
    installing = true
    Task {
      defer { installing = false }
      do {
        let file = try await Provider.download()
        guard NSWorkspace.shared.open(file) else { throw CoreError("无法打开安装器。") }
      } catch { report(error) }
    }
  }
}
