import SwiftUI
import UniformTypeIdentifiers

struct WorkspaceSheet: View {
  @ObservedObject var m: WorkspaceModel
  let kind: Dialog
  @State private var file: URL?
  @State private var url = ""
  @State private var group = ""
  @State private var restore = false
  @State private var remote = false
  @State private var error: String?
  var insecure: Bool { url.lowercased().hasPrefix("http://") }
  var host: String? { URL(string: url)?.host }
  var source: String { remote ? host ?? "" : file?.deletingPathExtension().lastPathComponent ?? "" }
  var valid: Bool {
    if !remote { return file != nil }
    guard let value = URL(string: url), let scheme = value.scheme?.lowercased() else {
      return false
    }
    return ["http", "https"].contains(scheme) && host != nil && value.user == nil
      && value.password == nil && value.fragment == nil
  }
  func pick() {
    let picker = NSOpenPanel()
    picker.allowedContentTypes = [.yaml, .json]
    picker.canChooseDirectories = false
    if picker.runModal() == .OK {
      file = picker.url
      error = nil
    }
  }
  func submit() {
    let bytes: Data
    if remote {
      bytes = Data(url.utf8)
    } else {
      do {
        guard let file, try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
        else { throw CoreError("Choose a regular file.") }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        bytes = try handle.read(upToCount: 4 * 1024 * 1024 + 1) ?? Data()
      } catch {
        self.error = "Could not read this file."
        return
      }
    }
    let name = group.isEmpty ? source : group
    url = ""
    m.sheet = nil
    m.page = "settings"
    m.send(
      [
        "op": "import", "group": name, "remote": remote, "allowHTTP": remote && insecureURL(bytes),
        "restore": restore,
      ], data: bytes)
  }
  func insecureURL(_ data: Data) -> Bool {
    String(decoding: data, as: UTF8.self).lowercased().hasPrefix("http://")
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 17) {
      switch kind {
      case .overwrite:
        OverwriteEditor(m: m, initial: m.overwrite)
      case .importYAML:
        Text(m.t("Import YAML")).font(.title2.bold())
        Picker(m.t("Source"), selection: $remote) {
          Text(m.t("Local File")).tag(false)
          Text("URL").tag(true)
        }.pickerStyle(.segmented).labelsHidden()
        if remote {
          SecureField(m.t("HTTP or HTTPS URL"), text: $url)
          if insecure {
            Label(
              m.t("HTTP is unencrypted. Anyone on the network may read or change this file."),
              systemImage: "exclamationmark.triangle"
            ).foregroundStyle(.orange)
          }
        } else {
          HStack {
            Button(m.t("Choose File…")) { pick() }
            Text(file?.lastPathComponent ?? m.t("No file selected")).lineLimit(1)
          }
        }
        LabeledContent(m.t("Group name")) {
          TextField(source.isEmpty ? m.t("File name or host") : source, text: $group)
        }
        Toggle(m.t("Restore previously removed servers"), isOn: $restore)
        Text(
          m.t("New servers appear in Other Servers. Existing routes and imported servers stay unchanged.")
        ).foregroundStyle(.secondary)
        if let error { Text(m.t(error)).foregroundStyle(.red) }
        HStack {
          cancel
          Spacer()
          Button(m.t(remote && insecure ? "Import over HTTP" : "Import")) { submit() }.disabled(
            !valid || m.busy
          ).keyboardShortcut(.defaultAction)
        }
      case .empty:
        Text(m.t("Choose a server for each route")).font(.title2.bold())
        Text(m.t("Routing is off. Open each empty route to add an enabled server."))
        ForEach(m.empty, id: \.self) { id in
          Button {
            m.sheet = nil
            m.page = id
          } label: {
            Label(m.title(id), systemImage: "arrow.right.circle")
          }.buttonStyle(.link)
        }
        cancel
      case .host:
        Text(m.t("Route all of VS Code?")).font(.title2.bold())
        Text(
          m.t("Installed extensions may use separate helpers. This choice includes the whole editor and its bundled processes. Independent tools keep their own routes.")
        )
        HStack {
          cancel
          Spacer()
          Button(m.t("Use entire app")) {
            m.sheet = nil
            if let (group, id) = m.proposedHost { m.set(group, [id]) }
            m.proposedHost = nil
          }
        }

      }
    }.padding(26).frame(width: kind == .overwrite ? 560 : 452).fixedSize(horizontal: false, vertical: true)
  }
  var cancel: some View { Button(m.t("Cancel")) { m.sheet = nil }.keyboardShortcut(.cancelAction) }
}
