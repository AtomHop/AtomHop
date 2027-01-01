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
    case .application: return "添加进程"
    case .subscription: return "添加订阅"
    case .enable: return "启用应用接管"
    case .terms: return "为此 Mac 启用 WARP"
    case .install: return "安装接管组件"
    }
  }
  private var action: String {
    switch kind {
    case .application: return "添加进程"
    case .subscription: return "导入节点"
    case .enable: return m.settings.trial.map { "试用 \($0) 秒" } ?? "启用接管"
    case .terms: return "同意条款并启用"
    case .install: return "下载并打开官方安装器"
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
          Text("输入准确的应用标识符或可执行文件名。不能使用路径、通配符或分隔符。")
          TextField("org.example.agent", text: $text).textFieldStyle(.roundedBorder).controlSize(
            .large)
        case .subscription:
          Text("请输入返回 YAML 节点列表的 HTTPS 地址。只读取节点，不导入来源中的接管和分流规则。")
          SecureField("https://…", text: $text).textFieldStyle(.roundedBorder).controlSize(.large)
          Text("地址仅用于本次下载，不会保存在偏好设置中。").font(.system(size: 12)).foregroundStyle(p.muted)
        case .terms:
          Text("自动模式可以经 Cloudflare WARP 连接到你的节点。若此 Mac 尚无设备身份，下次启动时将向 Cloudflare 注册，并在本机保存设备密钥。")
          Link(
            "阅读 Cloudflare Application Terms",
            destination: URL(string: "https://www.cloudflare.com/application/terms/")!)
          Text("继续即表示你已阅读并同意上述条款，且允许这台 Mac 注册。").foregroundStyle(p.muted)
        case .enable:
          Text(
            "AtomHop 会通过官方 ProxyBridge CLI 加载 \(m.settings.applications.count) 个应用的临时规则。首次启用时，macOS 会要求授权 ProxyBridge 系统扩展和网络配置。"
          )
          Text("这会关闭 ProxyBridge 自己的 DNS 代理。请勿同时运行其他网络管理工具，也不要强行退出接管组件。").foregroundStyle(p.muted)
          if let seconds = m.settings.trial {
            Label("规则就绪 \(seconds) 秒后自动停止。", systemImage: "timer").foregroundStyle(p.teal)
          }
        case .install:
          Text("仅应用接管需要 ProxyBridge。它是独立安装的官方签名组件，日常操作都在 AtomHop 内完成。")
          Text("将下载官方 4.3.0 安装包，核对内容和 Apple 公证后打开系统安装器。安装与扩展授权需要你确认。若已有其他网络工具在运行，请先保留现有网络。")
          Link("查看 ProxyBridge 官方发布页", destination: Provider.site)
        }
      }.lineSpacing(3).fixedSize(horizontal: false, vertical: true)
      HStack {
        Spacer()
        Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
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
