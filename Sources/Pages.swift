import SwiftUI

struct Configuration: View {
  @State private var showSkipped = false
  @ObservedObject var m: WorkspaceModel
  @Environment(\.colorScheme) var scheme
  var p: Paint { Paint(scheme) }
  var body: some View {
    VStack(alignment: .leading, spacing: 19) {
      HStack {
        Text(m.t("Configuration")).font(.system(size: 25, weight: .bold)).tracking(-0.6)
        Spacer()
        Picker(m.t("Language"), selection: $m.language) {
          Text(m.t("System Default")).tag(AppLanguage.system)
          Text(m.t("English")).tag(AppLanguage.en)
          Text(m.copybook.chinese["Chinese"] ?? "Chinese").tag(AppLanguage.chinese)
        }.fixedSize()
      }
      CoverageControl(m: m)
      HStack {
        Text(m.t("Servers")).font(.system(size: 17, weight: .semibold))
        Text("\(m.servers.count)").foregroundStyle(p.muted)
        Spacer()
        if !m.servers.isEmpty {
          ServerSearch(m: m)
          SortControl(m: m)
        }
        Button {
          m.sheet = .importYAML
        } label: {
          Label(m.t("Import YAML"), systemImage: "plus")
        }
        .buttonStyle(.borderedProminent).controlSize(.large).disabled(!m.ready || m.busy)
      }
      if m.notice != nil {
        HStack {
          Text(m.importSummary).font(.callout).foregroundStyle(p.teal)
          if let reasons = m.notice?.skipReasons, !reasons.isEmpty {
            Button(m.t("Why skipped?")) { showSkipped = true }
              .buttonStyle(.link)
              .popover(isPresented: $showSkipped) {
                ScrollView {
                  LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(reasons) { item in
                      Text(m.skipDescription(item)).fixedSize(horizontal: false, vertical: true)
                    }
                  }.padding(16)
                }
                .frame(width: 370, height: CGFloat(min(7, reasons.count) * 46 + 32))
              }
          }
          Spacer()
          Button {
            m.notice = nil
          } label: {
            Image(systemName: "xmark")
          }.buttonStyle(.plain)
        }
        if let count = m.notice?.ignoredSkipVerify, count > 0 {
          Text(m.t("Certificate checks stay on for %d servers that requested skipping them. They may fail to connect.", count))
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
      }
      if m.servers.isEmpty {
        VStack(spacing: 10) {
          Image(systemName: "doc.badge.plus").font(.system(size: 28)).foregroundStyle(p.teal)
          Text(m.t("Import servers from a file or URL")).font(.headline)
          Text(m.t("Only server definitions are imported. Your route choices stay here."))
            .foregroundStyle(p.muted)
        }.frame(maxWidth: .infinity, maxHeight: .infinity).plate(p)
      } else {
        let list = m.servers.matching(m.search)
        if list.isEmpty {
          Text(m.t("No matching servers")).foregroundStyle(p.muted).frame(
            maxWidth: .infinity, maxHeight: .infinity)
        } else {
          ServerGrid(m: m, servers: list, top: nil)
        }
      }
    }.padding(.horizontal, 30).padding(.top, m.message == nil ? 40 : 15).padding(.bottom, 22)
  }
}

struct CoverageControl: View {
  @ObservedObject var m: WorkspaceModel
  @State private var drag: Double?
  @Environment(\.colorScheme) var scheme
  private var levels: [Coverage] { Coverage.allCases }
  private var index: Int { levels.firstIndex(of: m.coverage) ?? 1 }
  private var selected: Int { Int((drag ?? Double(index)).rounded()) }
  func commit(_ i: Int) {
    drag = nil
    guard i >= 0, i < levels.count, i != index, !m.busy else { return }
    m.send(["op": "coverage", "level": levels[i].rawValue])
  }
  var body: some View {
    let p = Paint(scheme)
    VStack(alignment: .leading, spacing: 13) {
      HStack {
        Text(m.t("Proxy Coverage")).font(.system(size: 16, weight: .semibold))
        Spacer()
        Label(m.t("System Route"), systemImage: "globe").font(.callout).foregroundStyle(p.muted)
        Divider().frame(height: 14).padding(.horizontal, 4)
        Button(m.t("Advanced Settings")) { m.sheet = .overwrite }
          .buttonStyle(.link).disabled(m.busy)
      }
      GeometryReader { g in
        let gap = (g.size.width - 88) / 3
        let location = gap * (drag ?? Double(index))
        ZStack(alignment: .topLeading) {
          Capsule().fill(p.inner).frame(width: gap * 3, height: 5).offset(x: 44, y: 11)
          Capsule().fill(p.accent).frame(width: max(0, location), height: 5).offset(x: 44, y: 11)
          ForEach(0..<4, id: \.self) { i in
            Circle().fill(i <= selected ? p.accent : p.soft.opacity(0.48)).frame(
              width: 9, height: 9
            )
            .offset(x: 39.5 + CGFloat(i) * gap, y: 9)
            Button(m.t(levels[i].rawValue.capitalized)) { commit(i) }
              .buttonStyle(.plain).font(
                .system(size: 13, weight: i == selected ? .semibold : .regular)
              )
              .foregroundStyle(i == selected ? p.teal : p.muted)
              .frame(width: 88, height: 26).offset(x: CGFloat(i) * gap, y: 30)
          }
          Circle().fill(.white).frame(width: 21, height: 21).overlay(
            Circle().stroke(p.accent, lineWidth: 3)
          )
          .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
          .offset(x: 33.5 + location, y: 3)
          Color.clear.frame(width: g.size.width, height: 29).contentShape(Rectangle())
            .gesture(
              DragGesture(minimumDistance: 0).onChanged { v in
                drag = min(3, max(0, (v.location.x - 44) / gap))
              }.onEnded { _ in commit(selected) }
            )
            .focusable()
            .onMoveCommand { direction in
              if direction == .left { commit(index - 1) }
              if direction == .right { commit(index + 1) }
            }
            .accessibilityElement()
            .accessibilityLabel(m.t("System Route proxy coverage"))
            .accessibilityValue(m.t(levels[selected].rawValue.capitalized))
            .accessibilityAdjustableAction { action in
              commit(index + (action == .increment ? 1 : -1))
            }
        }
      }.frame(height: 56).disabled(m.busy)
      Text(m.t(levels[selected].hint)).font(.system(size: 13)).foregroundStyle(p.muted)
    }.padding(20).plate(p)
  }
}
