import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
  case system, en, chinese = "zh-Hans"
  var id: String { rawValue }

  func resolved(_ preferred: [String] = Locale.preferredLanguages) -> AppLanguage {
    guard self == .system else { return self }
    let tag = preferred.first?.lowercased().replacingOccurrences(of: "_", with: "-")
    return tag == "zh" || tag?.hasPrefix("zh-") == true ? .chinese : .en
  }
  static let key = "interfaceLanguage"
  static func saved(_ defaults: UserDefaults) -> AppLanguage {
    AppLanguage(rawValue: defaults.string(forKey: key) ?? "") ?? .system
  }
}

// The signed application supplies all translations. Never translate user input,
// server names, rule syntax or identifiers shared with the routing engine.
struct Copybook {
  let chinese: [String: String]
  init(_ resources: URL?) {
    let url = resources?.appendingPathComponent("zh-Hans.lproj/Localizable.strings")
    if let url, let data = try? Data(contentsOf: url),
      let strings = try? PropertyListSerialization.propertyList(from: data, format: nil)
        as? [String: String] {
      chinese = strings
    } else {
      chinese = [:]
    }
  }
}

extension WorkspaceModel {
  func t(_ key: String, _ args: CVarArg...) -> String {
    let text = resolvedLanguage == .chinese ? copybook.chinese[key] ?? key : key
    return args.isEmpty ? text : String(format: text, arguments: args)
  }

  func scope(_ note: String) -> String {
    if note.hasPrefix("Entire app · Detected "), note.hasSuffix(" · Connection owner unverified") {
      let names = note.dropFirst("Entire app · Detected ".count)
        .dropLast(" · Connection owner unverified".count)
      return t("Entire app · Detected %@ · Connection owner unverified",
        String(names).replacingOccurrences(of: " and ", with: t(" and ")))
    }
    return t(note)
  }

  func localizedIssue(_ text: String) -> String {
    if text.hasPrefix("Invalid overwrite at line "), let line = text.split(separator: " ").last,
       let number = Int(line) {
      return t("Check line %d. Put each rule on its own line under the rules key.", number)
    }
    return t(text)
  }
}
