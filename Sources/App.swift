import AppKit
import SwiftUI

@MainActor final class Host: NSObject, NSApplicationDelegate, NSWindowDelegate {
  private let m = WorkspaceModel()
  private var window: NSWindow!
  private var status: NSStatusItem!
  private var mark: AtomHopStatusIcon!
  private var terminating = false

  func applicationDidFinishLaunching(_ notification: Notification) {
    menu()
    m.onLanguage = { [weak self] in self?.menu() }
    NotificationCenter.default.addObserver(self, selector: #selector(localeChanged),
      name: NSLocale.currentLocaleDidChangeNotification, object: nil)
    let rect = NSRect(x: 0, y: 0, width: 1030, height: 710)
    window = NSWindow(
      contentRect: rect,
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered, defer: false)
    window.title = "AtomHop"
    window.isReleasedWhenClosed = false
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.titlebarSeparatorStyle = .none
    window.minSize = NSSize(width: 930, height: 620)
    window.delegate = self
    window.isMovableByWindowBackground = true
    let view = NSHostingView(rootView: Root(m: m))
    view.sizingOptions = []
    window.contentView = view
    window.setContentSize(rect.size)
    window.center()
    window.setFrameAutosaveName("AtomHop Main")
    status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    if let b = status.button {
      mark = AtomHopStatusIcon(button: b)
      b.action = #selector(show)
      b.target = self
      b.toolTip = "AtomHop · " + m.t("Stopped")
      b.setAccessibilityLabel("AtomHop")
    }
    m.onState = { [weak self] lit, text in
      self?.mark?.setRunning(lit)
      self?.status.button?.toolTip = "AtomHop · " + text
    }
    m.onDecline = { [weak self] reason in
      guard let m = self?.m else { return }
      if let reason {
        let alert = NSAlert()
        alert.messageText = m.t("Network access was not authorized")
        alert.informativeText = m.localizedIssue(reason)
        alert.addButton(withTitle: m.t("Quit AtomHop"))
        alert.runModal()
      }
      NSApp.terminate(nil)
    }
    m.onQuit = { [weak self] in
      self?.status.button?.isEnabled = false
      if let m = self?.m, let message = m.message {
        let alert = NSAlert()
        alert.messageText = m.t("Check the proxy before quitting")
        alert.informativeText = m.localizedIssue(message)
        alert.addButton(withTitle: m.t("OK"))
        alert.runModal()
      }
      NSApp.reply(toApplicationShouldTerminate: true)
    }
    m.load()
    open("system")
  }

  private func open(_ page: String) {
    m.visible = true
    if m.page != page { m.search = "" }
    m.page = page
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
  }
  func windowWillClose(_ notification: Notification) {
    if !m.ready && !terminating {
      NSApp.terminate(nil)
      return
    }
    m.visible = false
    if !terminating { NSApp.setActivationPolicy(.accessory) }
  }
  func applicationDidBecomeActive(_ notification: Notification) { m.refreshProvider() }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if !flag { open(m.page) }
    return true
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if terminating { return .terminateLater }
    if !m.ready && m.busy { return .terminateNow }
    terminating = true
    Task { @MainActor in m.quit() }
    return .terminateLater
  }
  @objc private func localeChanged() {
    if m.language == .system { m.refreshLanguage() }
  }
  @objc private func show() { open(m.page) }
  @objc private func settings() { if m.ready { open("settings") } }
  @objc private func toggle() { m.toggle() }
  @objc private func importFile() {
    guard m.ready else { return }
    open("settings")
    m.sheet = .importYAML
  }
  private func menu() {
    let main = NSMenu()
    func group(_ title: String) -> NSMenu {
      let g = NSMenu(title: title)
      main.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = g
      return g
    }
    let app = group(m.t("AtomHop"))
    app.addItem(withTitle: m.t("Configuration…"), action: #selector(settings), keyEquivalent: ",")
      .target =
      self
    app.addItem(withTitle: m.t("Open AtomHop"), action: #selector(show), keyEquivalent: "0").target =
      self
    app.addItem(.separator())
    app.addItem(
      withTitle: m.t("Hide AtomHop"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    app.addItem(
      withTitle: m.t("Quit AtomHop"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    let file = group(m.t("File"))
    file.addItem(withTitle: m.t("Import YAML…"), action: #selector(importFile), keyEquivalent: "o")
      .target =
      self
    file.addItem(withTitle: m.t("Start or Stop Proxy"), action: #selector(toggle), keyEquivalent: "k")
      .target = self
    file.addItem(
      withTitle: m.t("Close Window"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    let edit = group(m.t("Edit"))
    for (name, key, sel) in [
      ("Undo", "z", "undo:"), ("Cut", "x", "cut:"), ("Copy", "c", "copy:"),
      ("Paste", "v", "paste:"),
      ("Select All", "a", "selectAll:"),
    ] {
      edit.addItem(withTitle: m.t(name), action: Selector(sel), keyEquivalent: key)
    }
    NSApp.mainMenu = main
  }
}

#if !ATOMHOP_CHECKS
  @main enum AtomHop {
    @MainActor static func main() {
      signal(SIGPIPE, SIG_IGN)
      // The routing watchdog must run before AppKit creates a window or a menu.
      if CommandLine.arguments.dropFirst().elementsEqual(["--bridge-supervisor"]) {
        exit(ah_supervise())
      }
      let app = NSApplication.shared
      let host = Host()
      app.delegate = host
      withExtendedLifetime(host) { app.run() }
    }
  }
#endif
