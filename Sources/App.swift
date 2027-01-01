import AppKit
import SwiftUI

@MainActor final class Host: NSObject, NSApplicationDelegate, NSWindowDelegate {
  private let m = Model(core: .bundled)
  private let popover = NSPopover()
  private var window: NSWindow!
  private var status: NSStatusItem!
  private var mark: AtomHopStatusIcon!
  private var terminating = false

  func applicationDidFinishLaunching(_ notification: Notification) {
    menu()
    let rect = NSRect(x: 0, y: 0, width: 960, height: 650)
    window = NSWindow(
      contentRect: rect,
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered, defer: false)
    window.title = "AtomHop"
    window.isReleasedWhenClosed = false
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.titlebarSeparatorStyle = .none
    window.minSize = NSSize(width: 910, height: 600)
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
      b.action = #selector(togglePanel)
      b.target = self
      b.toolTip = "AtomHop · Stopped"
      b.setAccessibilityLabel("AtomHop")
    }
    popover.behavior = .transient
    popover.contentViewController = NSHostingController(rootView: QuickPanel(m: m))
    m.onState = { [weak self] lit, text in
      self?.mark?.setRunning(lit)
      self?.status.button?.toolTip = "AtomHop · " + text
    }
    m.showWindow = { [weak self] page in self?.open(page) }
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
    open(.overview)
  }

  private func open(_ page: Page) {
    popover.performClose(nil)
    m.page = page
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
  }
  func windowWillClose(_ notification: Notification) {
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
    if !m.running { return .terminateNow }
    terminating = true
    Task { @MainActor in m.quit() }
    return .terminateLater
  }
  @objc private func togglePanel() {
    guard let b = status.button else { return }
    if popover.isShown {
      popover.performClose(nil)
    } else {
      popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
    }
  }
  @objc private func show() { open(.overview) }
  @objc private func settings() { open(.settings) }
  @objc private func toggle() { m.toggle() }
  @objc private func importFile() {
    open(.settings)
    m.importFile()
  }
  private func menu() {
    let main = NSMenu()
    func group(_ title: String) -> NSMenu {
      let g = NSMenu(title: title)
      main.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = g
      return g
    }
    let app = group("AtomHop")
    app.addItem(withTitle: "Settings…", action: #selector(settings), keyEquivalent: ",").target =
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
