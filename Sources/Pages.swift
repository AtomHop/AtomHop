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
          TextField("搜索节点或协议", text: $m.search).textFieldStyle(.plain)
          if !m.search.isEmpty {
            Button {
              m.search = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.plain).foregroundStyle(p.muted).help("清除搜索")
          }
        }.padding(10).plate(p, 10)
        Button("自动选择") { m.select("auto") }.disabled(m.stage != .active || m.busy)
      }
      Text(m.running ? "切换前会重新验证连接，已有连接可以继续使用原线路。" : "启动代理后，可以锁定出口或恢复自动选路。")
        .font(.system(size: 12)).foregroundStyle(p.muted)
      if nodes.isEmpty {
        Text("没有匹配的节点").foregroundStyle(p.muted).padding(.vertical, 24)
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
              Menu("选择") {
                Button("锁定出口") { m.select(n.name) }
                Button("锁定出口与 WARP 入口") { m.select(n.name, warp: true) }
                  .disabled(m.snapshot?.warp.identityReady != true)
              }.fixedSize().disabled(m.stage != .active || m.busy)
            } else {
              Button("选择") { m.select(n.name) }.disabled(m.stage != .active || m.busy)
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
        Button(action: m.pickApp) { Label("选择应用", systemImage: "plus") }.buttonStyle(
          .borderedProminent)
        Button("填写进程名…") { m.panel = .application }
        Spacer()
        Text("\(items.count) / 32").monospacedDigit().foregroundStyle(p.muted)
      }.controlSize(.large).disabled(!m.canEdit)
      Text("只匹配列表中的应用标识符或进程名。辅助进程需要单独添加，同名进程可能共用规则。")
        .font(.system(size: 13)).foregroundStyle(p.muted)
      if items.isEmpty {
        VStack(spacing: 12) {
          Image(systemName: "square.stack.3d.up").font(.system(size: 28)).foregroundStyle(p.teal)
          Text("尚未选择应用").font(.system(size: 16, weight: .semibold))
          Text("当前只提供本机代理。添加第一个应用后，默认试用 30 秒。")
            .font(.system(size: 13)).foregroundStyle(p.muted)
        }.frame(maxWidth: .infinity).padding(.vertical, 38).plate(p)
      } else {
        VStack(spacing: 0) {
          ForEach(items, id: \.self) { id in
            SummaryRow(
              icon: "app", title: id,
              detail: m.snapshot?.capture.attached == true ? "规则已加载" : "启动后生效"
            ) {
              Button("移除") { m.removeApp(id) }.disabled(!m.canEdit)
            }
            if id != items.last { ThinLine().padding(.leading, 65) }
          }
        }.plate(p)
        SummaryRow(icon: "timer", title: "运行时长", detail: "试用到期后会停止本次代理，并请求清理规则。") {
          Picker(
            "运行时长",
            selection: Binding(
              get: { m.settings.trial ?? 0 },
              set: { seconds in
                var next = m.settings
                next.trial = seconds == 0 ? nil : seconds
                m.update(.reuse, prefs: next)
              })
          ) {
            ForEach([10, 30, 60, 120], id: \.self) { n in Text("\(n) 秒").tag(n) }
            Text("持续运行").tag(0)
          }.labelsHidden().fixedSize().disabled(!m.canEdit)
        }.plate(p)
      }
      SectionHeader(text: "接管组件")
      ProviderRow(m: m)
      Text(m.running ? "请先停止代理再调整应用。" : "回环、私网、链路本地和 SSH 端口保持直连。首次启用需在 macOS 中授权。")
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
      detail: m.providerReady ? "已安装，启动接管前将检查签名和网络冲突。" : "应用接管需要官方 4.3 或更高的 4.x 版本。"
    ) {
      if m.installing {
        ProgressView().controlSize(.small)
      } else if m.providerReady {
        Button("重新检查", action: m.refreshProvider)
      } else {
        Button(m.providerVersion == nil ? "安装…" : "更新…") { m.panel = .install }.disabled(m.running)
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
      SectionHeader(text: "节点来源")
      VStack(alignment: .leading, spacing: 10) {
        ImportActions(m: m)
        Text(m.running ? "停止代理后才能替换节点或端口。" : "重新导入会保留本机设置。订阅地址仅在本次请求中使用。")
          .foregroundStyle(p.muted).font(.system(size: 12))
      }.padding(.bottom, 3)
      if m.profile != nil {
        SectionHeader(text: "本机服务")
        VStack(spacing: 0) {
          SummaryRow(icon: "network", title: "监听端口", detail: "仅监听 127.0.0.1，范围为 1024–65535。") {
            HStack(spacing: 8) {
              TextField("端口", text: $port).frame(width: 75)
              Button("保存") {
                guard let n = Int(port), (1024...65535).contains(n) else {
                  m.message = "请输入有效端口。"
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
              Text("关闭").tag("off")
              Text("自动").tag("auto")
            }.labelsHidden().fixedSize().disabled(!m.canEdit)
          }
          if m.settings.warp == "auto" && m.snapshot?.warp.identityReady != true {
            ThinLine().padding(.leading, 65)
            SummaryRow(icon: "key", title: "设备授权", detail: "未注册时，启动前需要确认 Cloudflare 条款。") {
              Button("查看条款…") { m.changeWarp("auto") }.disabled(!m.canEdit)
            }
          }
        }.plate(p)
      }
      SectionHeader(text: "接管组件")
      ProviderRow(m: m)
      SectionHeader(text: "外观与版本")
      VStack(spacing: 0) {
        SummaryRow(icon: "circle.lefthalf.filled", title: "外观", detail: "菜单栏仅在服务就绪时点亮中央圆点。") {
          Picker("外观", selection: $m.appearance) {
            Text("跟随系统").tag(0)
            Text("浅色").tag(1)
            Text("深色").tag(2)
          }.labelsHidden().fixedSize()
        }
        ThinLine().padding(.leading, 65)
        SummaryRow(icon: "info.circle", title: "AtomHop", detail: "桌面端与 CLI 版本 \(Core.version)") {
          Link("使用说明", destination: URL(string: "https://github.com/AtomHop/atomhop-desktop")!)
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
    guard m.settings.warp != "off" else { return "使用普通入口，出口由当前节点提供。" }
    if let warp = m.snapshot?.warp {
      if warp.inUse { return "当前使用 WARP 入口，最终出口仍为所选节点。" }
      if warp.identityReady { return "设备已准备，\(warp.healthyCandidates) 条候选路径可用。" }
      return "设备待准备，暂时使用普通入口。"
    }
    return "需要时尝试 WARP，最终出口仍为所选节点。"
  }
}
