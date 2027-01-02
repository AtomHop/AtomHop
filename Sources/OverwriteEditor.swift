import SwiftUI

// A result is applicable only to the exact draft that was checked. An older
// successful result can never enable the button for a more recent edit.
struct OverwriteReview {
  let draft: String
  let ignored: [Int]
  let issue: String?

  func canSave(_ text: String, current: String) -> Bool {
    issue == nil && text != current && text == draft
  }

  @MainActor static func check(_ text: String, in model: WorkspaceModel) async -> OverwriteReview {
    do {
      let ignored = try await model.checkOverwrite(text)
      return OverwriteReview(draft: text, ignored: ignored, issue: nil)
    } catch {
      return OverwriteReview(draft: text, ignored: [], issue: message(error))
    }
  }

  static func message(_ error: Error) -> String {
    (error as? CoreError)?.message ?? "Could not apply the change. Check your files and permissions."
  }
}

struct OverwriteEditor: View {
  @ObservedObject var m: WorkspaceModel
  @State private var text: String
  @State private var review: OverwriteReview?
  @State private var saveError: String?
  @FocusState private var editing: Bool

  init(m: WorkspaceModel, initial: String) {
    self.m = m
    _text = State(initialValue: initial)
  }

  private var current: OverwriteReview? { review?.draft == text ? review : nil }
  private var canSave: Bool { !m.busy && current?.canSave(text, current: m.overwrite) == true }

  @MainActor private func save() async {
    guard canSave, let current else { return }
    do {
      let ignored = try await m.submitOverwrite(current.draft, confirmed: !current.ignored.isEmpty)
      if ignored.isEmpty { m.sheet = nil }
    } catch {
      saveError = OverwriteReview.message(error)
    }
  }

  var body: some View {
    let issue = saveError ?? current?.issue
    let ignored = current?.ignored ?? []
    VStack(alignment: .leading, spacing: 14) {
      Text(m.t("Advanced Settings")).font(.title2.bold())
      Text(m.t("Rules override matching routes. Local and protected VPN traffic stays on the system network. Server DNS is automatic. A custom list replaces the defaults for all routes."))
        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      ZStack(alignment: .topLeading) {
        TextEditor(text: $text).focused($editing)
          .autocorrectionDisabled().scrollContentBackground(.hidden)
          .accessibilityLabel(m.t("Advanced YAML settings")).disabled(m.busy)
        if text.isEmpty {
          Text(verbatim: "rules:\n  - DOMAIN-SUFFIX,example.org,DIRECT\ndns:\n  proxy-server-nameserver:\n    - https://dns.google/dns-query")
            .foregroundStyle(.tertiary).padding(.leading, 5).allowsHitTesting(false)
        }
      }.font(.system(.body, design: .monospaced)).padding(10).frame(height: 208)
        .background(.background, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(
          issue == nil ? Color.secondary.opacity(0.25) : Color.red.opacity(0.7)))
        .onChange(of: text) { _, _ in saveError = nil }
        .task(id: text) {
          let draft = text
          if draft != m.overwrite && !draft.isEmpty {
            do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
          }
          let checked = await OverwriteReview.check(draft, in: m)
          guard !Task.isCancelled && draft == text else { return }
          review = checked
        }
      if let issue {
        Text(m.localizedIssue(issue)).foregroundStyle(.red)
          .fixedSize(horizontal: false, vertical: true)
      } else if !ignored.isEmpty {
        let lines = ignored.prefix(8).map(String.init).joined(separator: ", ") + (ignored.count > 8 ? "…" : "")
        Text(m.t("Lines %@ match all traffic and will be ignored. Your default route stays unchanged.", lines))
          .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
      } else {
        Text(m.t("Leave this blank to remove custom rules. Changes apply to new connections."))
          .foregroundStyle(.secondary).font(.callout)
      }
      HStack {
        Button(m.t("Clear")) { text = "" }.disabled(text.isEmpty)
        Spacer()
        Button(m.t("Cancel")) { m.sheet = nil }.keyboardShortcut(.cancelAction)
        Button(m.t(ignored.isEmpty ? "Save" : "Save Other Rules")) {
          Task { @MainActor in await save() }
        }.keyboardShortcut("s", modifiers: .command).buttonStyle(.borderedProminent)
          .disabled(!canSave)
      }.disabled(m.busy)
    }.interactiveDismissDisabled(m.busy).onAppear { editing = true }
  }
}
