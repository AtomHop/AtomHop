import AppKit
import SwiftUI

struct Root: View {
  @ObservedObject var m: Model
  @Environment(\.colorScheme) var scheme
  var body: some View {
    let p = Paint(scheme)
    HStack(spacing: 0) {
      Sidebar(m: m).frame(width: 202).background(p.side)
      Divider()
      VStack(spacing: 0) {
        HStack {
          Text(m.page.rawValue).font(.system(size: 24, weight: .semibold))
          Spacer()
          Power(m: m)
        }.padding(.bottom, 20)
        if let info = m.message {
          HStack(alignment: .top, spacing: 9) {
            Image(systemName: "info.circle").foregroundStyle(p.teal)
            Text(info).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button {
              m.message = nil
            } label: {
              Image(systemName: "xmark")
            }.buttonStyle(.plain)
          }.padding(13).background(p.selected, in: RoundedRectangle(cornerRadius: 10)).padding(
            .bottom, 14)
        }
        if m.profile == nil && m.page != .settings {
          if m.busy {
            Spacer()
            ProgressView("Loading nodes…")
            Spacer()
          } else {
            Welcome(m: m)
          }
        } else {
          ScrollView {
            Group {
              switch m.page {
              case .overview: Overview(m: m)
              case .routes: Routes(m: m)
              case .applications: Applications(m: m)
              case .settings: Settings(m: m)
              }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 30)
          }.scrollIndicators(.automatic).id(m.page)
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.horizontal, 30).padding(.top, 40)
    }
    .frame(minWidth: 900, minHeight: 588).background(p.canvas)
    .foregroundStyle(p.title).tint(p.accent).ignoresSafeArea()
    .sheet(item: $m.panel) { panel in Sheet(m: m, kind: panel) }
  }
}

struct Sidebar: View {
  @ObservedObject var m: Model
  @Environment(\.colorScheme) var scheme
  var body: some View {
    let p = Paint(scheme)
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 9) {
        Brand(width: 33)
        Text("AtomHop").font(.system(size: 20, weight: .semibold)).tracking(-0.8)
      }.padding(.horizontal, 10).padding(.top, 41).padding(.bottom, 23)
      ForEach([Page.overview, .routes, .applications]) { item in
        row(item, p).disabled(item != .overview && m.profile == nil)
      }
      if m.profile != nil {
        HStack {
          Text("Agent").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.muted)
          Spacer()
          Button {
            m.page = .applications
            m.pickApp()
          } label: {
            Image(systemName: "plus").font(.system(size: 14, weight: .medium))
          }.buttonStyle(.plain).disabled(!m.canEdit).help("Add app")
        }.padding(.horizontal, 12).padding(.top, 24).padding(.bottom, 5)
        if m.settings.applications.isEmpty {
          Button {
            m.page = .applications
          } label: {
            HStack(spacing: 8) {
              Image(systemName: "app.dashed")
              Text("Choose app")
            }
            .font(.system(size: 13)).foregroundStyle(p.muted)
          }.buttonStyle(.plain).padding(.horizontal, 12).padding(.vertical, 5)
        }
        ScrollView {
          VStack(alignment: .leading, spacing: 1) {
            ForEach(m.settings.applications, id: \.self) { id in
              Button {
                m.page = .applications
              } label: {
                HStack(spacing: 8) {
                  Image(systemName: "app").font(.system(size: 15))
                  Text(id).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                  Spacer(minLength: 3)
                  Circle().fill(
                    m.snapshot?.capture.attached == true ? p.accent : p.soft.opacity(0.5)
                  )
                  .frame(width: 6, height: 6)
                }.padding(.vertical, 8).padding(.horizontal, 12).tapArea()
              }.buttonStyle(.plain).help(id)
            }
          }
        }
      }
      Spacer(minLength: 6)
      row(.settings, p)
      ThinLine().padding(.horizontal, 10).padding(.vertical, 9)
      HStack(spacing: 6) {
        Image(systemName: "terminal")
        Text("CLI  \(Core.version)").font(.system(size: 11)).lineLimit(1)
        Spacer()
      }.foregroundStyle(p.muted).padding(.horizontal, 12).padding(.bottom, 17)
    }.padding(.horizontal, 11)
  }
  func row(_ item: Page, _ p: Paint) -> some View {
    let chosen = m.page == item
    return Button {
      m.page = item
    } label: {
      HStack(spacing: 10) {
        Image(systemName: item.icon).font(.system(size: 16)).frame(width: 19)
        Text(item.rawValue).font(.system(size: 14, weight: chosen ? .semibold : .regular))
        Spacer()
        if let n = m.profile?.nodes.count, item == .routes {
          Text("\(n)").font(.system(size: 12)).foregroundStyle(p.muted)
        }
      }.foregroundStyle(chosen ? p.teal : p.title).padding(.horizontal, 11)
        .frame(height: 39).background(
          chosen ? p.selected : Color.clear, in: RoundedRectangle(cornerRadius: 10)
        ).tapArea()
    }.buttonStyle(.plain)
  }
}

struct QuickPanel: View {
  @ObservedObject var m: Model
  @Environment(\.colorScheme) var scheme
  var body: some View {
    let p = Paint(scheme)
    VStack(spacing: 0) {
      HStack {
        Brand(width: 26)
        Text("AtomHop").font(.system(size: 17, weight: .semibold)).tracking(-0.5)
        Spacer()
        Power(m: m)
      }.padding(18)
      ThinLine()
      VStack(alignment: .leading, spacing: 13) {
        if let profile = m.profile {
          HStack(spacing: 10) {
            Image(systemName: "globe").font(.system(size: 17)).foregroundStyle(p.teal)
              .frame(width: 34, height: 34).background(p.teal.opacity(0.08), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
              Text(m.current).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                .truncationMode(.middle)
              Text(
                m.snapshot?.routed == true
                  ? "\(m.path) · \(m.latency)" : "Nodes · \(profile.nodes.count)"
              )
              .font(.system(size: 11)).foregroundStyle(p.muted)
            }
            Spacer(minLength: 2)
            RoutePicker(m: m, compact: true)
          }.padding(13).plate(p, 13)
          Button {
            m.showWindow?(.applications)
          } label: {
            HStack {
              Text("App routing").font(.system(size: 12, weight: .medium))
              Spacer()
              Text(
                profile.capture.applications.isEmpty
                  ? "Off" : "Selected · \(profile.capture.applications.count)")
              Image(systemName: "chevron.right").font(.system(size: 10))
            }.foregroundStyle(p.muted).tapArea()
          }.buttonStyle(.plain)
          if let error = m.message {
            Text(error).lineLimit(3).font(.system(size: 12)).foregroundStyle(p.muted)
          } else if m.running && !m.lit {
            Text(m.caption).font(.system(size: 12)).foregroundStyle(p.muted).fixedSize(
              horizontal: false, vertical: true)
          } else {
            HStack(spacing: 6) {
              Image(systemName: "arrow.down")
              Text(History.display(m.history.down.last))
              Image(systemName: "arrow.up").padding(.leading, 7)
              Text(History.display(m.history.up.last))
              Spacer()
              Button(action: m.copyEndpoint) { Text(verbatim: ":\(m.port)") }.buttonStyle(.plain)
                .help(
                  "Copy local proxy address")
            }.monospacedDigit().font(.system(size: 12)).foregroundStyle(p.muted)
          }
        } else {
          Button {
            m.showWindow?(.overview)
          } label: {
            Label("Add nodes to get started", systemImage: "plus.circle").frame(maxWidth: .infinity)
              .padding(
                .vertical, 10)
          }.buttonStyle(.plain).plate(p, 10)
        }
      }.padding(16)
      ThinLine()
      HStack(spacing: 17) {
        Button {
          m.showWindow?(.overview)
        } label: {
          Label("Open AtomHop", systemImage: "macwindow")
        }
        Spacer()
        Button {
          m.showWindow?(.settings)
        } label: {
          Image(systemName: "gearshape")
        }.help("Settings")
        Button {
          NSApp.terminate(nil)
        } label: {
          Image(systemName: "power")
        }.help("Quit AtomHop")
      }.buttonStyle(.plain).foregroundStyle(p.muted).padding(.horizontal, 18).padding(.vertical, 13)
    }.frame(width: 354).fixedSize(horizontal: false, vertical: true)
      .foregroundStyle(p.title).background(p.side).tint(p.accent)
  }
}
