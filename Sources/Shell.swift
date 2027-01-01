import SwiftUI

struct Root: View {
  @ObservedObject var m: WorkspaceModel
  var body: some View {
    if m.ready {
      Dashboard(m: m)
    } else {
      AccessPrompt(m: m)
    }
  }
}

struct Dashboard: View {
  @ObservedObject var m: WorkspaceModel
  @Environment(\.colorScheme) var scheme
  var body: some View {
    let p = Paint(scheme)
    HStack(spacing: 0) {
      Sidebar(m: m).frame(width: 218).background(p.side)
      Rectangle().fill(p.rule).frame(width: 1)
      VStack(spacing: 0) {
        if let message = m.message {
          HStack {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(m.localizedIssue(message)).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(m.t("Dismiss")) { m.message = nil }
          }.padding(12).background(.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
            .padding(.horizontal, 26).padding(.top, 28)
        }
        if m.page == "settings" { Configuration(m: m) } else { RoutePage(m: m).id(m.page) }
      }.frame(maxWidth: .infinity, maxHeight: .infinity).background(p.canvas)
    }
    .foregroundStyle(p.title).tint(p.teal).ignoresSafeArea()
    .sheet(item: $m.sheet) { kind in WorkspaceSheet(m: m, kind: kind) }
    .alert(
      m.t("Remove this server?"),
      isPresented: Binding(get: { m.removing != nil }, set: { if !$0 { m.removing = nil } }),
      presenting: m.removing
    ) { s in
      Button(m.t("Cancel"), role: .cancel) {}
      Button(m.t("Remove"), role: .destructive) { m.send(["op": "remove", "id": s.id]) }
    } message: { s in
      let used = m.assigned(s)
      let impact =
        used.isEmpty
        ? m.t("No routes use this server.")
        : m.t("This will remove it from %@. Empty routes will block proxy requests.", used.joined(separator: ", "))
      Text("\(s.source) · \(s.name)\n\(impact)\n" + m.t("The original YAML will stay unchanged."))
    }
  }
}
struct Sidebar: View {
  @ObservedObject var m: WorkspaceModel
  @Environment(\.colorScheme) var scheme
  @State private var hover = false
  @Environment(\.accessibilityReduceMotion) var reduce
  var p: Paint { Paint(scheme) }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Button {
        m.toggle()
      } label: {
        HStack(spacing: 12) {
          ZStack {
            Circle().fill(p.card).shadow(color: .black.opacity(0.1), radius: 2, y: 1)
            Circle().stroke(hover ? p.accent.opacity(0.58) : p.rule, lineWidth: hover ? 2.5 : 0.7)
            if m.busy && !m.ready {
              ProgressView().controlSize(.small)
            } else if m.running {
              Brand(width: 38).overlay(Circle().fill(p.signal).frame(width: 8, height: 8))
                .transition(.scale.combined(with: .opacity))
            } else {
              Image(systemName: "power").font(.system(size: 26, weight: .medium))
                .transition(.scale.combined(with: .opacity))
            }
          }.frame(width: 56, height: 56).animation(
            reduce ? nil : .easeInOut(duration: 0.22), value: m.running)
          Text("AtomHop").font(.system(size: 22, weight: .bold)).tracking(-0.85)
        }.frame(maxWidth: .infinity).padding(.vertical, 12).tapArea()
      }.buttonStyle(.plain).disabled(!m.ready || m.busy).onHover { hover = $0 }
        .accessibilityLabel(m.t("AtomHop routing")).accessibilityValue(m.t(m.running ? "On" : "Off"))
        .help(m.t(m.running ? "Stop routing  ⌘K" : "Start routing  ⌘K"))
        .padding(.top, 34).padding(.bottom, 16)
      row("system", "System Route", "globe")
      ThinLine().padding(.vertical, 17).padding(.horizontal, 9)
      Text(m.t("Agents")).font(.system(size: 12, weight: .semibold)).foregroundStyle(p.muted)
        .padding(.horizontal, 12).padding(.bottom, 7)
      ScrollView {
        VStack(alignment: .leading, spacing: 3) {
          ForEach(m.owners) { owner in row(owner.id, owner.title, owner.icon) }
          if m.owners.isEmpty && m.ready {
            Text(m.t("No supported agents found")).font(.callout).foregroundStyle(p.soft).padding(12)
          }
        }
      }
      Spacer(minLength: 12)
      row("settings", "Configuration", "slider.horizontal.3").padding(.bottom, 18)
    }.padding(.horizontal, 13)
  }
  func row(_ id: String, _ text: String, _ icon: String) -> some View {
    let selected = m.page == id
    let inherits = m.follows(id)
    let verified = m.running && m.routes[id]?.verified == true
    let missing = m.owners.first(where: { $0.id == id })?.missing == true
    let waiting =
      m.running && !verified && m.routes[id]?.reason == "starting" && m.groups[id]?.isEmpty == false
    let warning = missing || (m.running && !verified && !waiting)
    let state =
      missing
      ? "Not installed"
      : inherits
        ? "System Route" : waiting ? "Checking" : warning ? "No route" : verified ? "Running" : ""
    return Button {
      m.page = id
      m.search = ""
    } label: {
      HStack(spacing: 10) {
        Image(systemName: icon).font(.system(size: 16, weight: .medium)).frame(width: 21)
        VStack(alignment: .leading, spacing: 2) {
          Text(m.t(text)).font(.system(size: 13.5, weight: selected ? .semibold : .medium)).lineLimit(1)
          if id != "settings" && (inherits || warning || waiting) {
            Text(m.t(state)).font(.system(size: 11)).foregroundStyle(p.muted)
          }
        }
        Spacer(minLength: 1)
        if id != "settings" {
          if inherits {
            Image(systemName: "globe").foregroundStyle(p.muted)
          } else if warning {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
          } else {
            Circle().fill(verified ? p.signal : p.soft.opacity(0.62)).frame(width: 8, height: 8)
          }
        }
      }.foregroundStyle(selected ? p.teal : p.title)
        .padding(.horizontal, 11).frame(minHeight: 44)
        .background(selected ? p.selected : Color.clear, in: RoundedRectangle(cornerRadius: 10))
        .tapArea()
    }.buttonStyle(.plain).accessibilityValue(id == "settings" ? "" : m.t(state))
  }
}
