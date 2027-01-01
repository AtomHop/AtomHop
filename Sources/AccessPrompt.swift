import SwiftUI

/// Before approval, the window contains no library, route controls, or
/// alternate paths into the app. Closing the window exits the host.
struct AccessPrompt: View {
  @ObservedObject var m: WorkspaceModel
  @Environment(\.colorScheme) var scheme
  var body: some View {
    let p = Paint(scheme)
    ZStack {
      p.side.ignoresSafeArea()
      VStack(alignment: .leading, spacing: 17) {
        HStack(spacing: 12) {
          Brand(width: 37)
          Text("AtomHop").font(.system(size: 22, weight: .bold)).tracking(-0.7)
        }
        if let message = m.message {
          Text(m.t("Access unavailable")).font(.title2.bold())
          Text(m.localizedIssue(message)).foregroundStyle(p.muted)
          Button(m.t("Quit AtomHop")) { m.decline() }
        } else if m.busy {
          HStack(spacing: 12) {
            ProgressView().controlSize(.small)
            Text(m.t(m.checkingAccess ? "Waiting for macOS approval…" : "Preparing AtomHop…")).font(
              .headline)
          }
          if m.checkingAccess {
            Text(m.t("Approve ProxyBridge in System Settings. This check times out after two minutes."))
              .foregroundStyle(p.muted)
            Button(m.t("Quit")) { m.decline() }.keyboardShortcut(.cancelAction)
          }
        } else if m.waitingForInstaller {
          Text(m.t("Finish installing ProxyBridge")).font(.title2.bold())
          Text(m.t("Complete the official installer, then return to AtomHop for network approval."))
            .foregroundStyle(p.muted)
          HStack {
            decline
            Spacer()
            Button(m.t("Check installation")) { m.refreshProvider() }.keyboardShortcut(.defaultAction)
          }
        } else {
          Text(m.t("Allow network access?")).font(.title2.bold())
          Text(
            m.t("AtomHop uses ProxyBridge to route connections on this Mac. macOS will ask you to approve its network extension and DNS access.")
          )
          if !m.providerReady {
            Text(m.t("The included ProxyBridge installer will open first.")).foregroundStyle(p.muted)
          }
          ThinLine()
          Text(
            m.t("By continuing, you accept the Cloudflare Application Terms and allow AtomHop to register this Mac for WARP when you first start routing.")
          )
          Link(
            m.t("Cloudflare Application Terms"),
            destination: URL(string: "https://www.cloudflare.com/application/terms/")!)
          Text(m.t("Routing stays off until you turn it on.")).font(.callout).foregroundStyle(p.muted)
          HStack {
            decline
            Spacer()
            Button(m.t(m.providerReady ? "Agree and Continue" : "Agree and Install")) { m.authorize() }
              .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
          }
        }
      }.fixedSize(horizontal: false, vertical: true).padding(30).frame(width: 468)
        .plate(p, 18).shadow(color: .black.opacity(0.06), radius: 12, y: 5)
    }.tint(p.teal)
  }
  private var decline: some View {
    Button(m.t("Decline and Quit")) { m.decline() }.keyboardShortcut(.cancelAction)
  }
}
