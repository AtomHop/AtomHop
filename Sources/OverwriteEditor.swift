import SwiftUI

struct OverwriteEditor: View {
  @ObservedObject var m: WorkspaceModel
  @State private var text: String
  @State private var ignored: [Int] = []
  @State private var problem: String?
  @FocusState private var editing: Bool

  init(m: WorkspaceModel, initial: String) {
    self.m = m
    _text = State(initialValue: initial)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(m.t("Overwrite")).font(.title2.bold())
      Text(m.t("These rules apply to all routes, including agents. Other requests keep their usual route."))
        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      ZStack(alignment: .topLeading) {
        TextEditor(text: $text).focused($editing)
          .autocorrectionDisabled().scrollContentBackground(.hidden)
          .accessibilityLabel(m.t("Custom YAML rules")).disabled(m.busy)
        if text.isEmpty {
          Text(verbatim: "rules:\n  - DOMAIN-SUFFIX,example.org,DIRECT\n  - IP-CIDR,192.0.2.0/24,DIRECT,no-resolve")
            .foregroundStyle(.tertiary).padding(.leading, 5).allowsHitTesting(false)
        }
      }.font(.system(.body, design: .monospaced)).padding(10).frame(height: 208)
        .background(.background, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(.secondary.opacity(0.25)))
        .onChange(of: text) { _, _ in ignored = []; problem = nil }
      if let problem {
        Text(m.localizedIssue(problem)).foregroundStyle(.red)
      } else if !ignored.isEmpty {
        let lines = ignored.prefix(8).map(String.init).joined(separator: ", ") + (ignored.count > 8 ? "…" : "")
        Text(m.t("Lines %@ match all traffic and will be ignored. Your default route stays unchanged.", lines))
          .foregroundStyle(.orange)
      } else {
        Text(m.t("Leave this blank to remove custom rules. Changes apply to new connections."))
          .foregroundStyle(.secondary).font(.callout)
      }
      HStack {
        Button(m.t("Clear")) { text = "" }.disabled(text.isEmpty)
        Spacer()
        Button(m.t("Cancel")) { m.sheet = nil }.keyboardShortcut(.cancelAction)
        Button(m.t(ignored.isEmpty ? "Save" : "Save Other Rules")) {
          Task { @MainActor in
            do {
              ignored = try await m.submitOverwrite(text, confirmed: !ignored.isEmpty)
              if ignored.isEmpty { m.sheet = nil }
            } catch {
              problem = (error as? CoreError)?.message ?? "Could not apply the change. Check your files and permissions."
            }
          }
        }.keyboardShortcut("s", modifiers: .command).buttonStyle(.borderedProminent)
          .disabled(text == m.overwrite)
      }.disabled(m.busy)
    }.interactiveDismissDisabled(m.busy).onAppear { editing = true }
  }
}
