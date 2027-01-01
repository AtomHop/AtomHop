import SwiftUI

extension Array where Element == Server {
  func matching(_ filter: String) -> [Server] {
    if filter.isEmpty { return self }
    return self.filter {
      ([$0.name, $0.label] + $0.sources).contains(where: {
        $0.localizedCaseInsensitiveContains(filter)
      })
    }
  }
}
struct SortControl: View {
  @ObservedObject var m: WorkspaceModel
  @Environment(\.colorScheme) var scheme
  var body: some View {
    let p = Paint(scheme)
    HStack(spacing: 3) {
      Menu {
        Picker(m.t("Sort by"), selection: $m.order) {
          ForEach(ServerOrder.allCases) { order in Text(m.t(order.title)).tag(order) }
        }
      } label: {
        HStack(spacing: 5) {
          Image(systemName: "line.3.horizontal.decrease")
          Text(m.t(m.order.title))
          Image(systemName: "chevron.down").font(.system(size: 9, weight: .medium))
        }.padding(.horizontal, 7).frame(height: 27).tapArea()
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(m.t("Sort servers"))
      Divider().frame(height: 14)
      Button {
        m.descending.toggle()
      } label: {
        Image(systemName: m.descending ? "arrow.down" : "arrow.up").font(
          .system(size: 12, weight: .medium)
        )
        .frame(width: 24, height: 27).tapArea()
      }.buttonStyle(.plain)
        .accessibilityLabel(m.t("Sort direction")).accessibilityValue(
          m.t(m.descending ? "Descending" : "Ascending")
        )
        .help(m.t(m.descending ? "Sort ascending" : "Sort descending"))
    }.foregroundStyle(p.muted).font(.system(size: 12, weight: .medium)).background(
      p.inner, in: RoundedRectangle(cornerRadius: 8))
  }
}
struct ServerSearch: View {
  @ObservedObject var m: WorkspaceModel
  @Environment(\.colorScheme) var scheme
  var body: some View {
    let p = Paint(scheme)
    HStack(spacing: 6) {
      Image(systemName: "magnifyingglass").foregroundStyle(p.soft)
      TextField(m.t("Search servers"), text: $m.search).textFieldStyle(.plain)
      if !m.search.isEmpty {
        Button {
          m.search = ""
        } label: {
          Image(systemName: "xmark.circle.fill")
        }.buttonStyle(.plain).accessibilityLabel(m.t("Clear search"))
      }
    }.padding(.horizontal, 9).frame(width: 172, height: 27).background(
      p.inner, in: RoundedRectangle(cornerRadius: 8))
  }
}

/// A nil placement means library management. Both trays use exactly the
/// same layout and sort preference as the library.
struct ServerGrid: View {
  @ObservedObject var m: WorkspaceModel
  let servers: [Server]
  let top: Bool?
  var body: some View {
    let group = top == nil ? nil : m.page
    let list = m.ordered(servers, in: group)
    ScrollView {
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 202), spacing: 10)], spacing: 10) {
        ForEach(list) { server in
          let card = ServerCard(m: m, s: server, top: top, group: group)
          if let group { card.draggable("atomhop/" + group + "/" + server.id) } else { card }
        }
      }.padding(2)
    }.id("\(m.order.rawValue)-\(m.descending)-\(m.search)")
  }
}

struct ServerCard: View {
  @ObservedObject var m: WorkspaceModel
  let s: Server
  let top: Bool?
  let group: String?
  @Environment(\.colorScheme) var scheme
  var p: Paint { Paint(scheme) }
  var active: Bool {
    guard m.running else { return false }
    if top == nil { return m.routes.values.contains { $0.verified && $0.node == s.id } }
    return top == true && m.current?.verified == true && m.current?.node == s.id
  }
  var body: some View {
    let reading = m.reading(s.id, in: group)
    let usage = top == nil ? m.assigned(s) : []
    let action = m.t(top.map { $0 ? "Remove from route" : "Add to route" } ?? "Remove server")
    let glyph = top.map { $0 ? "minus" : "plus" } ?? "trash"
    let tooltip = s.sources.joined(separator: ", ") + " · " + s.name + " · " + s.label
    HStack(spacing: 7) {
      VStack(alignment: .leading, spacing: 5) {
        HStack(spacing: 6) {
          if active { Circle().fill(p.signal).frame(width: 7, height: 7) }
          Text(s.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
        }
        HStack(spacing: 5) {
          Text(s.source).font(.caption).foregroundStyle(p.muted).lineLimit(1)
          if !usage.isEmpty {
            Text("·").foregroundStyle(p.soft)
            Text(usage.joined(separator: ", ")).font(.caption).foregroundStyle(p.teal).lineLimit(1)
          }
        }
        HStack(spacing: 6) {
          Text(s.label)
          Text("·")
          Text(reading?.ms.map { "\($0) ms" } ?? (reading == nil ? "—" : m.t("Timeout")))
            .monospacedDigit()
        }.font(.system(size: 11.5, weight: .medium)).foregroundStyle(active ? p.teal : p.muted)
      }.frame(maxWidth: .infinity, alignment: .leading)
      Button {
        if let top, let group { m.move(s.id, group: group, enabled: !top) } else { m.removing = s }
      } label: {
        Image(systemName: glyph).font(.system(size: 12, weight: .semibold))
          .frame(width: 25, height: 25).background(
            top == false ? p.selected : p.inner, in: Circle()
          )
          .foregroundStyle(top == false ? p.teal : p.muted)
      }.buttonStyle(.plain).disabled(m.busy).help(action).accessibilityLabel(action + ", " + s.name)
    }.padding(.horizontal, 13).frame(height: 80).plate(p, 12)
      .overlay(
        RoundedRectangle(cornerRadius: 12).strokeBorder(
          active ? p.accent : Color.clear, lineWidth: 1.4)
      )
      .help(tooltip + (usage.isEmpty ? "" : "\n" + usage.joined(separator: ", "))).contentShape(
        Rectangle())
  }
}
