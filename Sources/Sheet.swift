import AppKit
import SwiftUI

struct Sheet: View {
  @ObservedObject var m: Model
  let kind: Panel
  @State private var text = ""
  @Environment(\.dismiss) var dismiss
  @Environment(\.colorScheme) var scheme
  private var title: String {
    switch kind {
    case .application: return "Add a process"
    case .subscription: return "Add a subscription"
    case .enable: return "Enable app routing"
    case .terms: return "Enable WARP on this Mac"
    case .install: return "Install ProxyBridge"
    }
  }
  private var action: String {
    switch kind {
    case .application: return "Add a process"
    case .subscription: return "Import nodes"
    case .enable: return m.settings.trial.map { "Try for \($0) seconds" } ?? "Enable routing"
    case .terms: return "Agree and enable"
    case .install: return "Download and open installer"
    }
  }
  var body: some View {
    let p = Paint(scheme)
    VStack(alignment: .leading, spacing: 16) {
      Brand(width: 38)
      Text(title).font(.system(size: 21, weight: .semibold))
      Group {
        switch kind {
        case .application:
          Text(
            "Enter the exact bundle ID or executable name. Omit paths, wildcards and separators.")
          TextField("org.example.agent", text: $text).textFieldStyle(.roundedBorder).controlSize(
            .large)
        case .subscription:
          Text(
            "Enter an HTTPS URL that returns a YAML node list. AtomHop imports only the nodes and ignores routing rules."
          )
          SecureField("https://…", text: $text).textFieldStyle(.roundedBorder).controlSize(.large)
          Text("AtomHop uses this URL for one download and does not save it.").font(
            .system(size: 12)
          ).foregroundStyle(p.muted)
        case .terms:
          Text(
            "Auto mode can connect to your node through Cloudflare WARP. If this Mac has no device identity, AtomHop will register one with Cloudflare at the next start and store the device key locally."
          )
          Link(
            "Read the Cloudflare Application Terms",
            destination: URL(string: "https://www.cloudflare.com/application/terms/")!)
          Text("By continuing, you accept these terms and authorize registration on this Mac.")
            .foregroundStyle(p.muted)
        case .enable:
          Text(
            "AtomHop will load temporary rules for the selected apps (\(m.settings.applications.count)) through the official ProxyBridge CLI. On first use, macOS asks you to approve the ProxyBridge system extension and network configuration."
          )
          Text(
            "This turns off the ProxyBridge DNS proxy. Avoid running other network tools or force quitting ProxyBridge."
          ).foregroundStyle(p.muted)
          if let seconds = m.settings.trial {
            Label(
              "Stops automatically \(seconds) seconds after the rules are ready.",
              systemImage: "timer"
            ).foregroundStyle(p.teal)
          }
        case .install:
          Text(
            "Only app routing needs ProxyBridge. It is a separately installed, signed component. You manage your routes in AtomHop."
          )
          Text(
            "AtomHop will download the official 4.3.0 package and verify its checksum and Apple notarization before opening Installer. You approve installation and extension access. If you rely on an existing proxy, keep using the explicit mode."
          )
          Link("View ProxyBridge releases", destination: Provider.site)
        }
      }.lineSpacing(3).fixedSize(horizontal: false, vertical: true)
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button(action) { commit() }.keyboardShortcut(.defaultAction)
          .buttonStyle(.borderedProminent)
          .disabled(
            (kind == .application || kind == .subscription)
              && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }.padding(.top, 5)
    }.padding(26).frame(width: 440).tint(p.accent)
  }
  private func commit() {
    let value = text
    text = ""
    dismiss()
    switch kind {
    case .application: m.addApp(value)
    case .subscription: m.update(.subscription(value))
    case .terms: m.setWarp(consented: true)
    case .enable: m.start(confirmedApps: true)
    case .install: m.getProvider()
    }
  }
}
