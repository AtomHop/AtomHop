import AppKit
import CryptoKit

// Users can ask the app to open the system installer. Only
// the provider's unmodified, pinned and notarized package is eligible.
enum Provider {
  static let digest = "acc5c06c8a06ebe8d7ef99d3472bc0dbc2e15e7651c7a1191de81af668e457d2"
  static func validate(_ file: URL) throws {
    let metadata = try file.resourceValues(forKeys: [
      .isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey,
    ])
    guard metadata.isRegularFile == true, metadata.isSymbolicLink != true,
      let size = metadata.fileSize, size > 0, size < 8 * 1024 * 1024
    else {
      throw CoreError("The installer has an unexpected format.")
    }
    let hash = SHA256.hash(data: try Data(contentsOf: file)).map { String(format: "%02x", $0) }
      .joined()
    guard hash == digest else {
      throw CoreError("The installer checksum did not match. The file was left unopened.")
    }
    let check = Process()
    check.executableURL = URL(fileURLWithPath: "/usr/sbin/spctl")
    check.arguments = ["--assess", "--type", "install", file.path]
    check.standardInput = FileHandle.nullDevice
    check.standardOutput = FileHandle.nullDevice
    check.standardError = FileHandle.nullDevice
    try check.run()
    DispatchQueue.global().asyncAfter(deadline: .now() + 20) {
      if check.isRunning { check.terminate() }
    }
    check.waitUntilExit()
    guard check.terminationStatus == 0 else {
      throw CoreError("macOS could not verify the installer signature and notarization.")
    }
  }
  static func installer() async throws -> URL {
    guard let url = Bundle.main.url(forResource: "ProxyBridge", withExtension: "pkg") else {
      throw CoreError("The signed installer is missing. Reinstall AtomHop.")
    }
    try validate(url)
    return url
  }
}
