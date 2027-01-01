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
      b.toolTip = "AtomHop · Stopped"
      b.setAccessibilityLabel("AtomHop")
    }
    m.onState = { [weak self] lit, text in
      self?.mark?.setRunning(lit)
      self?.status.button?.toolTip = "AtomHop · " + text
    }
    m.onDecline = { reason in
      if let reason {
        let alert = NSAlert()
        alert.messageText = "Network access was not authorized"
        alert.informativeText = reason
        alert.addButton(withTitle: "Quit AtomHop")
        alert.runModal()
      }
      NSApp.terminate(nil)
    }
    m.onQuit = { [weak self] in
      self?.status.button?.isEnabled = false
      if let message = self?.m.message {
        let alert = NSAlert()
        alert.messageText = "Check the proxy before quitting"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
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
    let app = group("AtomHop")
    app.addItem(withTitle: "Configuration…", action: #selector(settings), keyEquivalent: ",")
      .target =
      self
    app.addItem(withTitle: "Open AtomHop", action: #selector(show), keyEquivalent: "0").target =
      self
    app.addItem(.separator())
    app.addItem(
      withTitle: "Hide AtomHop", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    app.addItem(
      withTitle: "Quit AtomHop", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    let file = group("File")
    file.addItem(withTitle: "Import YAML…", action: #selector(importFile), keyEquivalent: "o")
      .target =
      self
    file.addItem(withTitle: "Start or Stop Proxy", action: #selector(toggle), keyEquivalent: "k")
      .target = self
    file.addItem(
      withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    let edit = group("Edit")
    for (name, key, sel) in [
      ("Undo", "z", "undo:"), ("Cut", "x", "cut:"), ("Copy", "c", "copy:"),
      ("Paste", "v", "paste:"),
      ("Select All", "a", "selectAll:"),
    ] {
      edit.addItem(withTitle: name, action: Selector(sel), keyEquivalent: key)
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
