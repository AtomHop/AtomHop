import AppKit
import SwiftUI

struct SectionHeader: View {
  let text: String
  var body: some View {
    Text(text).font(.system(size: 15, weight: .semibold)).padding(.top, 6)
  }
}

struct Routes: View {
  @ObservedObject var m: Model
  @Environment(\.colorScheme) var scheme
  var body: some View {
    let p = Paint(scheme)
    let nodes = m.filtered
    VStack(alignment: .leading, spacing: 15) {
      HStack(spacing: 14) {
        HStack(spacing: 8) {
          Image(systemName: "magnifyingglass").foregroundStyle(p.muted)
          TextField("Search nodes or protocols", text: $m.search).textFieldStyle(.plain)
          if !m.search.isEmpty {
            Button {
              m.search = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.plain).foregroundStyle(p.muted).help("Clear search")
          }
        }.padding(10).plate(p, 10)
        Button("Automatic") { m.select("auto") }.disabled(m.stage != .active || m.busy)
      }
      Text(
        m.running
          ? "AtomHop checks the new route first. Existing connections can finish on their original route."
          : "Start the proxy to pin an exit or resume automatic routing."
      )
      .font(.system(size: 12)).foregroundStyle(p.muted)
      if nodes.isEmpty {
        Text("No matching nodes").foregroundStyle(p.muted).padding(.vertical, 24)
      }
      LazyVStack(spacing: 0) {
        ForEach(nodes) { n in
          let active = m.snapshot?.node == n.name
          HStack(spacing: 12) {
            Image(systemName: active ? "checkmark.circle.fill" : "globe")
              .font(.system(size: 19)).foregroundStyle(active ? p.accent : p.muted)
            VStack(alignment: .leading, spacing: 3) {
              Text(n.name).font(.system(size: 14, weight: .medium)).lineLimit(1).truncationMode(
                .middle)
              Text(n.protocolName.uppercased()).font(.system(size: 11, weight: .medium))
                .foregroundStyle(p.muted)
            }
            Spacer()
            if active { Text("\(m.path) · \(m.latency)").foregroundStyle(p.teal).monospacedDigit() }
            if m.settings.warp == "auto" {
              Menu("Choose") {
                Button("Pin exit") { m.select(n.name) }
                Button("Pin exit via WARP") { m.select(n.name, warp: true) }
                  .disabled(m.snapshot?.warp.identityReady != true)
              }.fixedSize().disabled(m.stage != .active || m.busy)
            } else {
              Button("Choose") { m.select(n.name) }.disabled(m.stage != .active || m.busy)
            }
          }.padding(.horizontal, 18).padding(.vertical, 12)
          if n.id != nodes.last?.id { ThinLine().padding(.leading, 52) }
        }
      }.plate(p)
    }
  }
}

struct Applications: View {
  @ObservedObject var m: Model
  @Environment(\.colorScheme) var scheme
  var body: some View {
    let p = Paint(scheme)
    let items = m.settings.applications
    VStack(alignment: .leading, spacing: 15) {
      HStack {
        Button(action: m.pickApp) { Label("Choose app", systemImage: "plus") }.buttonStyle(
          .borderedProminent)
        Button("Enter process name…") { m.panel = .application }
        Spacer()
        Text("\(items.count) / 32").monospacedDigit().foregroundStyle(p.muted)
      }.controlSize(.large).disabled(!m.canEdit)
      Text(
        "Rules match a bundle ID or process name. Add helpers separately. Processes with the same name may share a rule."
      )
      .font(.system(size: 13)).foregroundStyle(p.muted)
      if items.isEmpty {
        VStack(spacing: 12) {
          Image(systemName: "square.stack.3d.up").font(.system(size: 28)).foregroundStyle(p.teal)
          Text("No apps selected").font(.system(size: 16, weight: .semibold))
          Text("Only the local proxy is enabled. Add an app to try routing for 30 seconds.")
            .font(.system(size: 13)).foregroundStyle(p.muted)
        }.frame(maxWidth: .infinity).padding(.vertical, 38).plate(p)
      } else {
        VStack(spacing: 0) {
          ForEach(items, id: \.self) { id in
            SummaryRow(
              icon: "app", title: id,
              detail: m.snapshot?.capture.attached == true ? "Rules loaded" : "Applies on start"
            ) {
              Button("Remove") { m.removeApp(id) }.disabled(!m.canEdit)
            }
            if id != items.last { ThinLine().padding(.leading, 65) }
          }
        }.plate(p)
        SummaryRow(
          icon: "timer", title: "Session length",
          detail: "When the trial ends, AtomHop stops the proxy and requests rule cleanup."
        ) {
          Picker(
            "Session length",
            selection: Binding(
              get: { m.settings.trial ?? 0 },
              set: { seconds in
                var next = m.settings
                next.trial = seconds == 0 ? nil : seconds
                m.update(.reuse, prefs: next)
              })
          ) {
            ForEach([10, 30, 60, 120], id: \.self) { n in Text("\(n) seconds").tag(n) }
            Text("Until stopped").tag(0)
          }.labelsHidden().fixedSize().disabled(!m.canEdit)
        }.plate(p)
      }
      SectionHeader(text: "ProxyBridge")
      ProviderRow(m: m)
      Text(
        m.running
          ? "Stop the proxy before editing apps."
          : "Loopback, private networks, link-local addresses and SSH stay direct. macOS asks for approval on first use."
      )
      .foregroundStyle(p.muted).font(.system(size: 12))
    }
  }
}

struct ProviderRow: View {
  @ObservedObject var m: Model
  @Environment(\.colorScheme) var scheme
  var body: some View {
    let p = Paint(scheme)
    let version = m.providerVersion.map { " \($0)" } ?? ""
    SummaryRow(
      icon: "checkmark.shield", title: "ProxyBridge" + version,
      detail: m.providerReady
        ? "Installed. AtomHop checks the signature and network settings before routing."
        : "App routing requires ProxyBridge 4.3 or later in the 4.x series."
    ) {
      if m.installing {
        ProgressView().controlSize(.small)
      } else if m.providerReady {
        Button("Check again", action: m.refreshProvider)
      } else {
        Button(m.providerVersion == nil ? "Install…" : "Update…") { m.panel = .install }.disabled(
          m.running)
      }
    }.plate(p)
  }
}

struct Settings: View {
  @ObservedObject var m: Model
  @Environment(\.colorScheme) var scheme
  @State private var port = ""
  var body: some View {
    let p = Paint(scheme)
    VStack(alignment: .leading, spacing: 13) {
      SectionHeader(text: "Node source")
      VStack(alignment: .leading, spacing: 10) {
        ImportActions(m: m)
        Text(
          m.running
            ? "Stop the proxy before replacing nodes or changing ports."
            : "Importing preserves local settings. The subscription URL is used once."
        )
        .foregroundStyle(p.muted).font(.system(size: 12))
      }.padding(.bottom, 3)
      if m.profile != nil {
        SectionHeader(text: "Local proxy")
        VStack(spacing: 0) {
          SummaryRow(
            icon: "network", title: "Listening port",
            detail: "Only on 127.0.0.1. Choose a port from 1024 to 65535."
          ) {
            HStack(spacing: 8) {
              TextField("Port", text: $port).frame(width: 75)
              Button("Save") {
                guard let n = Int(port), (1024...65535).contains(n) else {
                  m.message = "Enter a valid port."
                  return
                }
                var next = m.settings
                next.port = n
                m.update(.reuse, prefs: next)
              }.disabled(port == String(m.port))
            }.disabled(!m.canEdit)
          }
          ThinLine().padding(.leading, 65)
          SummaryRow(icon: "cloud", title: "Cloudflare WARP", detail: warpDetail) {
            Picker("WARP", selection: Binding(get: { m.settings.warp }, set: { m.changeWarp($0) }))
            {
              Text("Off").tag("off")
              Text("Auto").tag("auto")
            }.labelsHidden().fixedSize().disabled(!m.canEdit)
          }
          if m.settings.warp == "auto" && m.snapshot?.warp.identityReady != true {
            ThinLine().padding(.leading, 65)
            SummaryRow(
              icon: "key", title: "Device consent",
              detail: "New devices require acceptance of the Cloudflare terms before startup."
            ) {
              Button("Read terms…") { m.changeWarp("auto") }.disabled(!m.canEdit)
            }
          }
        }.plate(p)
      }
      SectionHeader(text: "ProxyBridge")
      ProviderRow(m: m)
      SectionHeader(text: "Appearance and version")
      VStack(spacing: 0) {
        SummaryRow(
          icon: "circle.lefthalf.filled", title: "Appearance",
          detail: "The center dot turns orange when the proxy is ready."
        ) {
          Picker("Appearance", selection: $m.appearance) {
            Text("System").tag(0)
            Text("Light").tag(1)
            Text("Dark").tag(2)
          }.labelsHidden().fixedSize()
        }
        ThinLine().padding(.leading, 65)
        SummaryRow(icon: "info.circle", title: "AtomHop", detail: "Desktop and CLI \(Core.version)")
        {
          Link(
            "User guide", destination: URL(string: "https://github.com/AtomHop/atomhop-desktop")!)
        }
      }.plate(p)
    }
    .onAppear {
      port = String(m.port)
      m.refreshProvider()
    }
    .onChange(of: m.port) { _, n in port = String(n) }
  }
  var warpDetail: String {
    guard m.settings.warp != "off" else { return "Connect to the selected node without WARP." }
    if let warp = m.snapshot?.warp {
      if warp.inUse { return "WARP is active. Your selected node remains the exit." }
      if warp.identityReady {
        return "Device ready. Available WARP routes · \(warp.healthyCandidates)"
      }
      return "Device pending. Connecting without WARP for now."
    }
    return "Use WARP when needed and keep the selected exit."
  }
}
