import AppKit
import Security

/// Routing belongs to the host which owns a socket. No broad shell, Node,
/// interpreter, or terminal selector is generated for script-based CLIs.
struct Agent: Identifiable, Equatable, Sendable {
  let id: String
  let title: String
  let icon: String
  let targets: [String]
  var scope = ""
  var missing: Bool { targets.isEmpty }

  static func discover() -> [Agent] {
    let home = FileManager.default.homeDirectoryForCurrentUser
    let fm = FileManager.default
    let roots = [
      URL(fileURLWithPath: "/Applications"), home.appendingPathComponent("Applications"),
    ]
    var list: [Agent] = []
    var bundles: [String] = []
    func verified(_ path: URL, _ id: String, _ team: String) -> Bool {
      if path.pathExtension == "app" && Bundle(url: path)?.bundleIdentifier != id { return false }
      var code: SecStaticCode?
      var requirement: SecRequirement?
      let flags = SecCSFlags(rawValue: 0)
      let expression =
        "anchor apple generic and identifier \"\(id)\" and certificate leaf[subject.OU] = \"\(team)\""
      guard SecStaticCodeCreateWithPath(path as CFURL, flags, &code) == errSecSuccess,
        let code,
        SecRequirementCreateWithString(expression as CFString, flags, &requirement)
          == errSecSuccess,
        let requirement
      else { return false }
      return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }
    func app(
      _ names: [String], _ id: String, _ team: String, _ title: String, _ icon: String,
      _ note: String
    ) {
      var candidates = roots.flatMap { root in
        names.map { root.appendingPathComponent($0 + ".app") }
      }
      if let installed = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
        !installed.path.hasPrefix("/Volumes/")
      {
        candidates.append(installed)
      }
      let paths =
        candidates
        .filter { verified($0, id, team) }.map { $0.resolvingSymlinksInPath().path }
      guard !paths.isEmpty else { return }
      bundles += paths
      let targets = [id] + Set(paths).sorted().map { $0 + "/*" }
      list.append(Agent(id: id, title: title, icon: icon, targets: targets, scope: note))
    }
    app(
      ["Codex", "ChatGPT"], "com.openai.codex", "2DC432GLL2", "Codex",
      "chevron.left.forwardslash.chevron.right", "Entire app and embedded tools")
    app(
      ["Antigravity"], "com.google.antigravity", "EQHXZ8M8AV", "Antigravity", "triangle",
      "Entire app and embedded tools")
    let extensions = home.appendingPathComponent(".vscode/extensions")
    let entries =
      (try? fm.contentsOfDirectory(at: extensions, includingPropertiesForKeys: nil)) ?? []
    var embedded: [String: Set<String>] = [:]
    var plugins = Set<String>()
    for folder in entries {
      guard
        ["openai.chatgpt-", "anthropic.claude-code-"].contains(
          where: folder.lastPathComponent.hasPrefix),
        let data = try? Data(contentsOf: folder.appendingPathComponent("package.json")),
        let pkg = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let publisher = pkg["publisher"] as? String, let name = pkg["name"] as? String
      else { continue }
      let tool: String
      let publisherTeam: String
      let identity: String
      let relative: [String]
      switch publisher.lowercased() + "." + name.lowercased() {
      case "openai.chatgpt":
        tool = "Codex"
        publisherTeam = "2DC432GLL2"
        identity = "codex"
        relative = ["bin/macos-aarch64/codex", "bin/darwin-arm64/codex", "bin/macos-arm64/codex"]
      case "anthropic.claude-code":
        tool = "Claude Code"
        publisherTeam = "Q6L2SF6YDW"
        identity = "com.anthropic.claude-code"
        relative = ["resources/native-binary/claude", "bin/claude"]
      default: continue
      }
      let helpers = relative.map { folder.appendingPathComponent($0).resolvingSymlinksInPath() }
        .filter {
          $0.path.hasPrefix(folder.path + "/") && fm.isExecutableFile(atPath: $0.path)
            && verified($0, identity, publisherTeam)
        }
      if helpers.isEmpty {
        plugins.insert(tool)
      } else {
        embedded[tool, default: []].formUnion(helpers.map(\.path))
      }
    }
    for tool in embedded.keys.sorted() {
      let paths = Array(embedded[tool] ?? []).sorted()
      list.append(
        Agent(
          id: tool == "Codex" ? "vscode.codex" : "vscode.claude", title: tool + " · VS Code",
          icon: "curlybraces", targets: paths, scope: "Dedicated extension executable"))
    }
    // Installation alone cannot establish network ownership. Offer an
    // explicit whole-host choice, never alias a CLI to its editor.
    if !plugins.isEmpty {
      let scope =
        "Entire app · Detected " + plugins.sorted().joined(separator: " and ")
        + " · Connection owner unverified"
      app(
        ["Visual Studio Code"], "com.microsoft.VSCode", "UBF8T346G9", "VS Code", "curlybraces",
        scope)
    }
    let dirs =
      [
        "/opt/homebrew/bin", "/usr/local/bin", home.path + "/.local/bin",
        home.path + "/.npm-global/bin", home.path + "/.bun/bin",
      ]
      + (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
      .filter { $0.hasPrefix("/") }
    for (name, title, icon) in [
      ("codex", "Codex CLI", "terminal"), ("claude", "Claude Code", "asterisk"),
      ("agy", "Antigravity CLI", "terminal"),
    ] {
      var targets = Set<String>()
      for dir in Set(dirs) {
        let file = URL(fileURLWithPath: dir).appendingPathComponent(name)
        guard fm.isExecutableFile(atPath: file.path) else { continue }
        let real = file.resolvingSymlinksInPath()
        guard !bundles.contains(where: { real.path.hasPrefix($0 + "/") }),
          !real.path.contains(".app/"), !real.path.contains(";"),
          real.lastPathComponent == name
            || (name == "claude"
              && real.path.hasPrefix(home.path + "/.local/share/claude/versions/")),
          let handle = try? FileHandle(forReadingFrom: real)
        else { continue }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 4), Self.native(head) else { continue }
        let signed: Bool
        switch name {
        case "claude": signed = verified(real, "com.anthropic.claude-code", "Q6L2SF6YDW")
        case "codex": signed = verified(real, "codex", "2DC432GLL2")
        default: signed = verified(real, "agy", "EQHXZ8M8AV")
        }
        if signed { targets.insert(real.path) }
      }
      if !targets.isEmpty {
        list.append(
          Agent(
            id: "cli." + name, title: title, icon: icon, targets: targets.sorted(),
            scope: "Standalone executable"))
      }
    }
    return list
  }

  static func native(_ header: Data) -> Bool {
    [[0xcf, 0xfa, 0xed, 0xfe], [0xca, 0xfe, 0xba, 0xbe], [0xca, 0xfe, 0xba, 0xbf]].contains(
      Array(header))
  }
}
