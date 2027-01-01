import AppKit
import CryptoKit

// Direct-download users may ask the app to open Apple's installer. Only
// the provider's unmodified, pinned and notarized package is eligible.
enum Provider {
  static let site = URL(
    string: "https://github.com/InterceptSuite/ProxyBridge/releases/tag/v4.3.0_Macos")!
  static let package = URL(
    string:
      "https://github.com/InterceptSuite/ProxyBridge/releases/download/v4.3.0_Macos/ProxyBridge-v4.3.0-Universal-Installer.pkg"
  )!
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
  static func download() async throws -> URL {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 25
    config.timeoutIntervalForResource = 90
    config.httpCookieStorage = nil
    let session = URLSession(configuration: config)
    defer { session.finishTasksAndInvalidate() }
    let (file, response) = try await session.download(from: package)
    guard (response as? HTTPURLResponse)?.statusCode == 200, response.url?.scheme == "https" else {
      throw CoreError("Download failed. Check your connection or visit the official release page.")
    }
    let fm = FileManager.default
    let folder = fm.temporaryDirectory.appendingPathComponent(
      "io.atomhop." + UUID().uuidString, isDirectory: true)
    try fm.createDirectory(
      at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    let installer = folder.appendingPathComponent(package.lastPathComponent)
    do {
      try fm.moveItem(at: file, to: installer)
      try validate(installer)
      return installer
    } catch {
      try? fm.removeItem(at: folder)
      throw error
    }
  }
}
