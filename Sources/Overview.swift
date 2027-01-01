import SwiftUI

struct RoutePage: View {
  @ObservedObject var m: WorkspaceModel
  @Environment(\.colorScheme) var scheme
  var p: Paint { Paint(scheme) }
  var body: some View {
    let agent = m.owners.first { $0.id == m.page }
    let inherits = m.follows(m.page)
    let enabled = Set(m.groups[m.page] ?? [])
    let available = m.servers.filter { !enabled.contains($0.id) }
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        VStack(alignment: .leading, spacing: 5) {
          Text(m.title(m.page)).font(.system(size: 25, weight: .bold)).tracking(-0.6)
          Text(
            agent.map {
              m.scope($0.scope) + " · " + m.t(inherits ? "Follows System Route" : "Dedicated servers only")
            } ?? m.t("For apps without a dedicated route")
          )
          .font(.system(size: 13)).foregroundStyle(p.muted).lineLimit(2)
        }
        Spacer()
        if agent != nil && !inherits {
          Button(m.t("Use System Route")) { m.set(m.page, nil) }.disabled(m.busy)
        }
        if m.servers.isEmpty {
          Button(m.t("Import YAML…")) { m.sheet = .importYAML }.buttonStyle(.borderedProminent).disabled(
            !m.ready || m.busy)
        }
      }
      Connection(m: m)
      if let move = m.lastMove, move.group == m.page {
        HStack {
          Image(systemName: "checkmark.circle").foregroundStyle(p.teal)
          Text(m.t("Route updated")).foregroundStyle(p.muted)
          Button(m.t("Undo")) { m.undo() }.buttonStyle(.link).keyboardShortcut("z", modifiers: .command)
          Spacer()
          Button {
            m.lastMove = nil
          } label: {
            Image(systemName: "xmark")
          }.buttonStyle(.plain)
        }.padding(.horizontal, 6).font(.callout)
      }
      GeometryReader { geo in
        VStack(alignment: .leading, spacing: 14) {
          Tray(m: m, top: true, servers: m.servers.filter { enabled.contains($0.id) })
            .frame(height: max(122, min(geo.size.height * 0.5, enabled.count > 3 ? 216 : 132)))
          ThinLine()
          Tray(m: m, top: false, servers: available)
        }
      }
    }.padding(.horizontal, 29).padding(.top, m.message == nil ? 40 : 16).padding(.bottom, 20)
  }
}
struct Connection: View {
  @ObservedObject var m: WorkspaceModel
  @Environment(\.colorScheme) var scheme
  var body: some View {
    let p = Paint(scheme)
    let route = m.current
    let verified = m.running && route?.verified == true
    let pending = route?.reason == "starting"
    let status =
      !m.running
      ? "Stopped" : route?.online == false ? "Offline" : pending ? "Checking…" : "No route"
    let rate = m.rates[m.effective]
    let ingress = route?.ingress == "warp" ? "WARP" : m.t("Standard")
    return HStack(spacing: 15) {
      ZStack {
        RoundedRectangle(cornerRadius: 12).fill(p.selected.opacity(0.72))
        Image(systemName: verified ? "point.3.connected.trianglepath.dotted" : "server.rack")
          .font(.system(size: 23)).foregroundStyle(p.teal)
      }.frame(width: 46, height: 46)
      VStack(alignment: .leading, spacing: 5) {
        Text(m.t(m.follows(m.page) ? "Via System Route" : "Current server")).font(
          .system(size: 12, weight: .medium)
        ).foregroundStyle(p.muted)
        Text(verified ? (m.active?.name ?? "—") : m.t(status)).font(.system(size: 19, weight: .semibold))
          .tracking(-0.4).lineLimit(1)
        if let server = m.active, verified {
          Text(server.source + "  ·  " + server.label + "  ·  " + ingress)
            .font(.system(size: 12)).foregroundStyle(p.muted).lineLimit(1)
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
      Divider().frame(height: 45)
      metric("Latency", route?.ms.map { "\($0) ms" } ?? "—", "waveform.path.ecg", p.muted)
      metric("Download", Rates.display(m.running ? rate?.down : 0), "arrow.down", p.teal)
      metric("Upload", Rates.display(m.running ? rate?.up : 0), "arrow.up", p.orange)
    }.padding(.horizontal, 20).frame(height: 110).plate(p)
  }
  func metric(_ desc: String, _ text: String, _ icon: String, _ color: Color) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack(spacing: 4) {
        Image(systemName: icon).foregroundStyle(color)
        Text(m.t(desc)).foregroundStyle(Paint(scheme).muted)
      }.font(.system(size: 12, weight: .medium))
      Text(text).font(.system(size: 15, weight: .semibold)).monospacedDigit().lineLimit(1)
        .minimumScaleFactor(0.82)
    }.frame(width: 96, alignment: .leading)
  }
}
struct Tray: View {
  @ObservedObject var m: WorkspaceModel
  let top: Bool
  let servers: [Server]
  @State private var targeted = false
  @Environment(\.colorScheme) var scheme
  var p: Paint { Paint(scheme) }
  var body: some View {
    let list = top ? servers : servers.matching(m.search)
    let title = top ? "Enabled Servers" : "Other Servers"
    let empty =
      top
      ? (m.follows(m.page)
        ? "Add a server here to create a dedicated route."
        : "Drag servers here or use + to enable them.")
      : (!servers.isEmpty
        ? "No matching servers"
        : m.servers.isEmpty
          ? "Import YAML to add servers." : "All servers are enabled. Drag one here to remove it.")
    VStack(alignment: .leading, spacing: 9) {
      HStack(spacing: 8) {
        Text(m.t(title)).font(.system(size: 16, weight: .semibold))
        Text("\(servers.count)").font(.system(size: 12, weight: .semibold)).foregroundStyle(p.muted)
          .padding(.horizontal, 7).padding(.vertical, 2).background(p.inner, in: Capsule())
        Spacer()
        if top && !m.servers.isEmpty { SortControl(m: m) }
        if !top && !servers.isEmpty { ServerSearch(m: m) }
      }.frame(height: 28)
      ZStack {
        if list.isEmpty {
          Text(m.t(empty)).font(.system(size: 13)).foregroundStyle(p.muted)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(
              RoundedRectangle(cornerRadius: 12).strokeBorder(
                p.soft.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        } else {
          ServerGrid(m: m, servers: list, top: top)
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
          targeted ? p.selected.opacity(0.65) : Color.clear, in: RoundedRectangle(cornerRadius: 12)
        )
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { values, _ in
          guard let item = values.first,
            let id = m.servers.first(where: { item == "atomhop/" + m.page + "/" + $0.id })?.id,
            !m.busy
          else { return false }
          m.move(id, group: m.page, enabled: top)
          return true
        } isTargeted: {
          targeted = $0
        }
    }
  }
}
