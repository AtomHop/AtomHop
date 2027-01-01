import SwiftUI

struct Power: View {
  @ObservedObject var m: Model
  @Environment(\.colorScheme) var scheme
  var body: some View {
    HStack(spacing: 10) {
      if m.busy || m.stage == .checking || m.stage == .stopping {
        ProgressView().controlSize(.small)
      }
      Text(m.status).foregroundStyle(Paint(scheme).muted).font(.system(size: 13, weight: .medium))
        .lineLimit(1).minimumScaleFactor(0.8)
      Toggle("Enable proxy", isOn: Binding(get: { m.running }, set: { _ in m.toggle() }))
        .labelsHidden().toggleStyle(.switch).tint(Paint(scheme).accent)
        .disabled(
          m.stage == .stopping || (!m.running && (m.busy || m.profile == nil || m.installing))
        )
        .help(m.running ? "Stop proxy" : "Start proxy")
    }
  }
}

struct ImportActions: View {
  @ObservedObject var m: Model
  var body: some View {
    HStack(spacing: 12) {
      Button(action: m.importFile) { Label("Import YAML", systemImage: "doc.badge.plus") }
        .buttonStyle(.borderedProminent)
      Button {
        m.panel = .subscription
      } label: {
        Label("Add subscription", systemImage: "link")
      }
    }.controlSize(.large).disabled(!m.canEdit)
  }
}

struct Welcome: View {
  @ObservedObject var m: Model
  @Environment(\.colorScheme) var scheme
  var body: some View {
    let p = Paint(scheme)
    VStack(spacing: 0) {
      Spacer()
      Journey(destination: "auto", online: true).frame(maxWidth: 580)
      Text("Choose a route for your apps").font(.system(size: 25, weight: .semibold)).padding(
        .top, 26)
      Text("Import nodes from a YAML file or HTTPS subscription. Start with a local proxy.")
        .font(.system(size: 14)).foregroundStyle(p.muted).padding(.top, 11)
      ImportActions(m: m).padding(.top, 28)
      Text("Node credentials are stored on this Mac").font(.system(size: 12)).foregroundStyle(
        p.soft
      )
      .padding(.top, 16)
      Spacer()
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

struct RoutePicker: View {
  @ObservedObject var m: Model
  var compact = false
  @Environment(\.colorScheme) var scheme
  var body: some View {
    let p = Paint(scheme)
    Menu {
      Button("Automatic") { m.select("auto") }
      Divider()
      ForEach(Array((m.profile?.nodes ?? []).prefix(16))) { node in
        Button(node.name) { m.select(node.name) }
      }
      if (m.profile?.nodes.count ?? 0) > 16 {
        Divider()
        Button("All routes…") { m.showWindow?(.routes) }
      }
    } label: {
      HStack(spacing: 5) {
        if !compact {
          Image(
            systemName: m.snapshot?.selection == "auto" || m.snapshot == nil
              ? "wand.and.stars" : "pin")
        }
        Text(m.snapshot?.selection == "auto" || m.snapshot == nil ? "Automatic" : "Manual")
          .font(.system(size: 12, weight: .medium))
        Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .medium))
      }.foregroundStyle(p.teal)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(p.accent.opacity(0.09), in: Capsule())
    }
    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
    .disabled(m.stage != .active || m.busy)
  }
}

struct Rate: View {
  let upload: Bool
  let samples: [Double]
  @Environment(\.colorScheme) var scheme
  var body: some View {
    let p = Paint(scheme)
    HStack(alignment: .bottom, spacing: 7) {
      VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 4) {
          Image(systemName: upload ? "arrow.up" : "arrow.down").foregroundStyle(
            upload ? p.orange : p.teal)
          Text(upload ? "Upload" : "Download").foregroundStyle(p.muted)
        }.font(.system(size: 12, weight: .medium))
        Text(History.display(samples.last)).font(.system(size: 18, weight: .medium))
          .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
      }
      Spacer(minLength: 0)
      Spark(upload: upload, samples: samples)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct RouteCard: View {
  @ObservedObject var m: Model
  @Environment(\.colorScheme) var scheme
  private var city: String {
    let raw = m.current.lowercased()
    // Normalize international node labels without changing the label shown to the user.
    let key =
      raw.utf8.allSatisfy { $0 < 128 }
      ? raw
      : (raw.applyingTransform(.toLatin, reverse: false) ?? raw)
        .folding(
          options: [.diacriticInsensitive, .caseInsensitive],
          locale: Locale(identifier: "en_US_POSIX"))
    for (tag, patterns) in [
      ("tokyo", ["dong jing", "tokyo", "tokio"]), ("frankfurt", ["frankfurt", "fa lan ke fu"]),
      ("singapore", ["singapore", "xin jia po"]),
      ("sanfrancisco", ["jiu jin shan", "san francisco"]),
    ] {
      if patterns.contains(where: { key.contains($0) }) { return tag }
    }
    return m.snapshot?.routed == true ? "node" : "auto"
  }
  var body: some View {
    let p = Paint(scheme)
    VStack(spacing: 0) {
      VStack(spacing: 0) {
        HStack {
          Text(m.snapshot?.routed == true ? m.path : "Default route").font(
            .system(size: 14, weight: .semibold))
          Spacer()
          RoutePicker(m: m)
        }.padding(.horizontal, 22).padding(.top, 14)
        Journey(destination: city, online: m.snapshot?.routed == true)
          .overlay(alignment: .top) {
            if m.snapshot?.routed == true {
              Text(m.latency).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                .foregroundStyle(p.teal).padding(.top, 9)
            }
          }
        HStack(spacing: 0) {
          Text("This Mac").frame(maxWidth: .infinity)
          Spacer().frame(maxWidth: .infinity)
          Text(m.current).lineLimit(1).truncationMode(.middle).help(m.current).frame(
            maxWidth: .infinity)
        }.font(.system(size: 13, weight: .semibold)).padding(.bottom, 18)
      }.background(
        p.color(0xF0F8F8, 0x203539), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
      ThinLine()
      HStack(spacing: 20) {
        VStack(alignment: .leading, spacing: 5) {
          Text("Active TCP connections").font(.system(size: 12, weight: .medium)).foregroundStyle(
            p.muted)
          Text("\(m.snapshot?.traffic.activeTcp ?? 0)").font(.system(size: 20, weight: .medium))
            .monospacedDigit()
        }.frame(maxWidth: .infinity, alignment: .leading)
        Divider().frame(height: 40)
        Rate(upload: false, samples: m.history.down)
        Divider().frame(height: 40)
        Rate(upload: true, samples: m.history.up)
      }.padding(.horizontal, 22).padding(.vertical, 16)
    }.plate(p)
  }
}

struct SummaryRow<Right: View>: View {
  let icon: String
  let title: String
  let detail: String
  @ViewBuilder var right: () -> Right
  @Environment(\.colorScheme) var scheme
  var body: some View {
    let p = Paint(scheme)
    HStack(spacing: 13) {
      Image(systemName: icon).font(.system(size: 16, weight: .medium))
        .foregroundStyle(p.teal).frame(width: 34, height: 34).background(
          p.teal.opacity(0.08), in: Circle())
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.system(size: 14, weight: .medium)).lineLimit(1).truncationMode(.middle)
        Text(detail).font(.system(size: 12)).foregroundStyle(p.muted).fixedSize(
          horizontal: false, vertical: true)
      }
      Spacer(minLength: 10)
      right()
    }.padding(.horizontal, 18).padding(.vertical, 13)
  }
}

struct Overview: View {
  @ObservedObject var m: Model
  @Environment(\.colorScheme) var scheme
  var body: some View {
    let p = Paint(scheme)
    VStack(alignment: .leading, spacing: 20) {
      RouteCard(m: m)
      HStack {
        Text("Network status").font(.system(size: 17, weight: .semibold))
        Spacer()
        Text(m.caption).foregroundStyle(p.muted).font(.system(size: 12))
      }
      VStack(spacing: 0) {
        SummaryRow(
          icon: "network", title: "127.0.0.1:\(m.port)",
          detail: "HTTP CONNECT and SOCKS5 share this local port"
        ) {
          Button("Copy SOCKS address", action: m.copyEndpoint)
        }
        ThinLine().padding(.leading, 65)
        SummaryRow(
          icon: "arrow.triangle.branch", title: "Nodes · \(m.profile?.nodes.count ?? 0)",
          detail: m.running
            ? "Healthy at last check · \(m.snapshot?.healthy ?? 0)"
            : "Routes are verified at startup"
        ) {
          Button("View routes") { m.page = .routes }
        }
        ThinLine().padding(.leading, 65)
        SummaryRow(
          icon: "square.stack.3d.up",
          title: m.settings.applications.isEmpty
            ? "Explicit proxy" : "Selected apps · \(m.settings.applications.count)",
          detail: m.settings.applications.isEmpty
            ? "Only clients configured to use the local proxy are routed"
            : m.snapshot?.capture.attached == true
              ? "Rules loaded. Verify each app with a new connection."
              : "macOS approval is required for app routing"
        ) {
          Button("Manage apps") { m.page = .applications }
        }
      }.plate(p)
    }
  }
}
