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
              Brand(width: 38)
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
    let indicator = id == "settings" ? nil : m.indicator(id)
    return Button {
      m.page = id
      m.search = ""
    } label: {
      HStack(spacing: 10) {
        Image(systemName: icon).font(.system(size: 16, weight: .medium)).frame(width: 21)
        VStack(alignment: .leading, spacing: 2) {
          Text(m.t(text)).font(.system(size: 13.5, weight: selected ? .semibold : .medium)).lineLimit(1)
          if let indicator, indicator.showsCaption {
            Text(m.t(indicator.label)).font(.system(size: 11)).foregroundStyle(p.muted)
          }
        }
        Spacer(minLength: 1)
        if let indicator {
          RouteStatus(indicator: indicator, visible: m.visible)
            .frame(width: 16, height: 16).accessibilityHidden(true)
        }
      }.foregroundStyle(selected ? p.teal : p.title)
        .padding(.horizontal, 11).frame(minHeight: 44)
        .background(selected ? p.selected : Color.clear, in: RoundedRectangle(cornerRadius: 10))
        .tapArea()
    }.buttonStyle(.plain).accessibilityValue(indicator.map { m.t($0.label) } ?? "")
  }
}

enum RouteIndicator {
  case inherited, stopped, checking, ready, unavailable, missing

  var label: String {
    switch self {
    case .inherited: return "Follows System Route"
    case .stopped: return "Stopped"
    case .checking: return "Checking"
    case .ready: return "Running"
    case .unavailable: return "No route"
    case .missing: return "Not installed"
    }
  }

  var showsCaption: Bool { self != .stopped && self != .ready }
}

private struct RouteStatus: View {
  let indicator: RouteIndicator
  let visible: Bool
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let p = Paint(scheme)
    switch indicator {
    case .inherited:
      Image(systemName: "globe").foregroundStyle(p.muted)
    case .unavailable, .missing:
      Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
    case .stopped, .checking:
      Circle().fill(p.soft.opacity(0.65)).frame(width: 8, height: 8)
    case .ready:
      ZStack {
        if visible && !reduceMotion {
          Circle().fill(p.signal).frame(width: 16, height: 16)
            .phaseAnimator([false, true]) { ring, expanded in
              ring.scaleEffect(expanded ? 1 : 0.6).opacity(expanded ? 0.08 : 0.28)
            } animation: { _ in .easeInOut(duration: 1.25) }
        }
        Circle().fill(p.signal).frame(width: 8, height: 8)
      }
    }
  }
}
