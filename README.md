# AtomHop for Mac

Choose which apps use a proxy, switch routes and watch traffic from the menu bar. The SwiftUI and AppKit interface includes the [AtomHop CLI](https://github.com/AtomHop/atomhop-cli). You can manage the connection in one app without a terminal or a TUN device.

**0.1.0-alpha.5 preview for Apple Silicon and macOS 14 or later.** The proxy starts stopped. Opening AtomHop leaves system proxy settings, extensions and WARP registration untouched.

![AtomHop overview showing a verified route to Tokyo and live traffic](Docs/Overview.png)

<details>
<summary>Menu bar and dark appearance</summary>

<img src="Docs/Menu-Dark.png" width="354" alt="AtomHop menu bar panel with the current route and local proxy address">

![AtomHop overview in dark mode](Docs/Overview-Dark.png)

</details>

The screenshots use sample data from integration tests. The installed app displays the status and traffic reported by its bundled CLI.

## Install

**We recommend a local build for this preview.** The downloadable app has an ad hoc signature and lacks Developer ID signing and Apple notarization. It failed our Gatekeeper distribution assessment. [Apple explains how macOS handles downloaded apps](https://support.apple.com/en-us/102445). Keep Gatekeeper enabled. The official ProxyBridge signature covers its own component and extension only.

With current Xcode Command Line Tools for your macOS release, use the [AtomHop tap](https://github.com/AtomHop/homebrew-tap) to compile the Swift app locally with a checksum-verified CLI. You can also [build from source](#build-and-test).

```sh
brew install atomhop/tap/atomhop-local
atomhop-local
```

To **download the prebuilt preview** through Homebrew, use the cask. This also installs [ProxyBridge](https://formulae.brew.sh/cask/proxybridge) as a separately signed dependency. If you already installed it manually, avoid forcing a replacement. macOS may block the desktop app even after a successful cask installation.

```sh
brew install --cask atomhop/tap/atomhop-desktop
```

For a standalone download, get the ZIP and its checksum from [GitHub Releases](https://github.com/AtomHop/atomhop-desktop/releases/tag/v0.1.0-alpha.5). In the same directory, run `shasum -a 256 -c AtomHop-v0.1.0-alpha.5-macos-arm64.zip.sha256`. The archive contains one `AtomHop.app`. The explicit proxy works without ProxyBridge. All desktop builds share local state, so run only one at a time.

## First connection

1. In **Overview**, choose **Import YAML** or **Add subscription**. The source must include an inline `proxies` list. See [supported node formats](https://github.com/AtomHop/atomhop-cli/blob/v0.1.0-alpha.5/docs/compatibility.md). Only nodes are imported. Ports, app selectors and routing rules stay under your control. Failed imports keep the last saved profile. Stop the proxy before importing an update.
2. Start the proxy with the switch in the upper right. HTTP CONNECT and SOCKS5 share `127.0.0.1:17897` by default. Change the port in **Settings**. Loopback, private and link-local destinations stay direct. Public requests are rejected until a route passes verification.
3. Search **Routes** by node or protocol. Automatic mode ranks routes in the background. A manual choice pins the exit. AtomHop verifies a fresh connection before displaying the new route. Established connections can finish on the original path.
4. To use WARP, select **Auto** under **Settings**. The first registration requires acceptance of the [Cloudflare Application Terms](https://www.cloudflare.com/application/terms/). WARP changes how you reach a node. The selected node remains your exit. Auto mode can use a regular route if registration or the handshake fails.
5. Close the window to keep AtomHop in the menu bar. Only the center dot turns orange when the route and any requested rules are ready. **Quit AtomHop** stops the service owned by this app.

| Shortcut | Action |
|---|---|
| ⌘O | Import YAML |
| ⌘K | Start or stop the proxy |
| ⌘0 | Open the main window |
| ⌘, | Open settings |
| ⌘Q | Quit AtomHop |

## Route selected apps

Stop the proxy, open **App routing**, then select an app or enter its exact process name. The first app defaults to a 30-second trial. Choose 10, 30, 60 or 120 seconds, or run until stopped. The timer starts when rules are ready. Ending a trial stops the proxy and requests cleanup.

- App routing uses the [official ProxyBridge CLI](https://proxybridge.interceptsuite.com/docs/macos-cli/) in `/Applications/ProxyBridge.app`, version 4.3 or later in the 4.x series. If you built locally or downloaded the ZIP, you can request the 4.3.0 installer in Settings. AtomHop checks its pinned SHA-256 and the macOS package assessment before opening Installer. You confirm installation.
- On first use, macOS asks you to approve the **ProxyBridge** system extension and network configuration. ProxyBridge remains visible as a separate system component. Use AtomHop for daily operation and keep the ProxyBridge graphical interface closed. Its CLI turns off its own DNS proxy. The system resolver can still send requests independently.
- Specify 1 to 32 exact bundle IDs or process names. Helper processes need separate entries. Processes with the same name may share a rule. TCP port 22, loopback, private and link-local destinations stay direct. A loaded rule confirms provider readiness. Verify each app's route with a fresh connection.
- If another network manager is active, start with the explicit proxy. AtomHop rejects known conflicts but cannot detect every client. Avoid testing app routing on a connection you depend on for remote management. Let the provider shut down normally. After a power loss, forced quit or unconfirmed cleanup, review macOS network settings and ProxyBridge for leftover state.

## Local data and removal

AtomHop stores plaintext node credentials and any device keys in the private directory `~/Library/Application Support/AtomHop/State`. Keep this directory out of shared folders and version control. The subscription URL goes to the CLI on standard input for a single download. The limit is 4 MiB and redirects are refused. The provider receives temporary app rules and the local SOCKS address. Other users on the same Mac can reach the unauthenticated loopback port.

Quit AtomHop before running `brew uninstall --cask atomhop-desktop` or `brew uninstall atomhop-local`. These commands preserve profiles, the WARP identity and the separately installed ProxyBridge component.

## Build and test

From the root of this repository, use fresh `build` and `dist` directories.

```sh
bash Scripts/fetch-cli.sh build
bash Scripts/build.sh build/atomhop-v0.1.0-alpha.5-macos-arm64 dist
ditto -xk dist/*.zip build/unpacked
bash Scripts/test.sh build/unpacked/AtomHop.app --snapshots build/screens
open build/unpacked/AtomHop.app
```

The build pins the CLI version and digest, verifies extracted files and signatures, and packages the Apple Silicon app with the CLI and license notices. CI publishes verified artifacts from the default branch. Test executables, sample data and third-party system extensions stay outside the app.

The integration test runs under a regular user in a temporary directory with an independent watchdog and a 70-second limit. Repeat `--watch-pid PID` to monitor existing processes and network state. Optional `--vendor-package PATH` assesses a package without opening Installer.

Coverage includes invalid subscriptions, profile changes, occupied ports, repeated starts and stops, exclusive ownership, loopback traffic, counters, WARP consent and port release. A GitHub-hosted Mac also opens the extracted application, checks its window by process and requests a normal quit. Local integration tests render offscreen. These checks leave app routing, live WARP registration and system approval to a separate [macOS acceptance test](https://github.com/AtomHop/atomhop-cli/blob/v0.1.0-alpha.5/docs/macos.md).

Source is available under the [MIT license](LICENSE). Dependency licenses ship in `Contents/Resources/CLI`.
