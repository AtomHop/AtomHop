# AtomHop for Mac

Choose which apps use a proxy, switch routes and watch traffic from the menu bar. The native Mac app links the same [Rust engine](https://github.com/AtomHop/atomhop-cli/tree/v0.1.0-alpha.6/src) as the standalone CLI. Run an explicit proxy or use WARP in one app process, without a terminal, CLI installation or TUN device.

**0.1.0-alpha.6 preview for Apple Silicon and macOS 14 or later.** The proxy starts stopped. Opening AtomHop leaves system proxy settings, extensions and WARP registration untouched.

![AtomHop overview showing a verified route to Tokyo and live traffic](Docs/Overview.png)

<details>
<summary>Menu bar and dark appearance</summary>

<img src="Docs/Menu-Dark.png" width="354" alt="AtomHop menu bar panel with the current route and local proxy address">

![AtomHop overview in dark mode](Docs/Overview-Dark.png)

</details>

The screenshots use sample data from integration tests. The installed app displays live snapshots from the in-process engine.

## Install

On an Apple Silicon Mac with [Homebrew](https://brew.sh/) on your shell path and up-to-date Apple Command Line Tools, paste this line in Terminal. It builds AtomHop on your Mac and opens the main window.

```sh
brew install atomhop/tap/atomhop && atomhop
```

The [Homebrew formula](https://github.com/AtomHop/homebrew-tap) checks the SHA-256 hashes of the Swift source and a precompiled Rust static library. The Apple Command Line Tools compile the Swift UI and link the engine into a single executable. Homebrew installs the resulting app and a short launcher script. You can install without Rust or the full Xcode app. You can close Terminal when the window opens. For later launches, run `atomhop` or keep the app in your Dock.

Homebrew manages the local build in `$(brew --prefix)/opt/atomhop/libexec/AtomHop.app`. It has a local ad hoc signature. Keep [macOS protections](https://support.apple.com/en-us/102445) enabled. If you used an earlier formula or cask, follow the [upgrade instructions](https://github.com/AtomHop/homebrew-tap#upgrade-or-remove). Your existing profile stays in place.

If you use the [standalone CLI](https://github.com/AtomHop/atomhop-cli) too, keep its executable in a separate directory and run `./atomhop` there. The Homebrew command `atomhop` opens the Mac app.

## How it runs

- **Explicit proxy and WARP** run inside the app. Swift calls the linked engine directly for imports, lifecycle, route changes and status. No separate AtomHop CLI, control socket or background agent is required.
- **Routing selected apps** additionally needs the official ProxyBridge installation. For that session only, a second invocation of the app executable monitors the host and owns the ProxyBridge CLI. If the app quits or misses heartbeats, the watchdog requests cleanup. The system extension runs under macOS control.
- **Standalone CLI** users can get the [Linux and macOS archives](https://github.com/AtomHop/atomhop-cli/releases/tag/v0.1.0-alpha.6) separately. The CLI and Desktop have independent state directories by default.

## First connection

1. In **Overview**, choose **Import YAML** or **Add subscription**. The source must include an inline `proxies` list. See [supported node formats](https://github.com/AtomHop/atomhop-cli/blob/v0.1.0-alpha.6/docs/compatibility.md). Only nodes are imported. Ports, app selectors and routing rules stay under your control. Failed imports keep the last saved profile. Stop the proxy before importing an update.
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

- App routing uses the [official ProxyBridge CLI](https://proxybridge.interceptsuite.com/docs/macos-cli/) in `/Applications/ProxyBridge.app`, version 4.3 or later in the 4.x series. If it is missing, request the 4.3.0 installer in Settings. AtomHop checks its pinned SHA-256 and the macOS package assessment before opening Installer. You confirm installation.
- On first use, macOS asks you to approve the **ProxyBridge** system extension and network configuration. ProxyBridge remains visible as a separate system component. Use AtomHop for daily operation and keep the ProxyBridge graphical interface closed. Its CLI turns off its own DNS proxy. The system resolver can still send requests independently.
- Specify 1 to 32 exact bundle IDs or process names. Helper processes need separate entries. Processes with the same name may share a rule. TCP port 22, loopback, private and link-local destinations stay direct. A loaded rule confirms provider readiness. Verify each app's route with a fresh connection.
- If another network manager is active, start with the explicit proxy. AtomHop rejects known conflicts but cannot detect every client. Avoid testing app routing on a connection you depend on for remote management. Let the provider shut down normally. After a power loss, forced quit or unconfirmed cleanup, review macOS network settings and ProxyBridge for leftover state.

## Local data and removal

AtomHop stores plaintext node credentials and any device keys in the private directory `~/Library/Application Support/AtomHop/State`. Keep this directory out of shared folders and version control. The engine uses your subscription URL in memory for one download. The limit is 4 MiB and redirects are refused. The provider receives temporary app rules and the local SOCKS address. Other users on the same Mac can reach the unauthenticated loopback port.

Quit AtomHop before running `brew uninstall --formula atomhop/tap/atomhop`. Removal preserves your private state and the optional, separately installed ProxyBridge component.

## Build and test

For contributors running integration tests from a checkout, use an Apple Silicon Mac with Apple Command Line Tools, Python 3 and Rust 1.90.0. Rust is only required to rebuild the engine. Start in this checkout with fresh `build` and `dist` directories.

```sh
export RUSTUP_TOOLCHAIN=1.90.0
rustup toolchain install 1.90.0 --profile minimal --target aarch64-apple-darwin
bash Scripts/fetch-core.sh build
bash Scripts/build.sh build/core dist
ditto -xk dist/*.zip build/unpacked
bash Scripts/test.sh build/unpacked/AtomHop.app build/core --snapshots build/screens
```

The build verifies the SHA-256 of a pinned engine source archive, uses the locked Rust dependencies with the CLI feature disabled, then links the static library into a single Swift executable. The desktop workflow packs the static library, header and license files with `Scripts/package-core.py`. It extracts the archive and uses those exact inputs for the app build and integration tests. The release workflow publishes the verified engine archive and its checksum. The [Homebrew workflow](https://github.com/AtomHop/homebrew-tap/actions/workflows/test.yml) tests the published install command, the visible window, relaunch, loopback proxying and removal. Test executables, sample data and third-party system extensions stay outside the app.

The integration test runs under a regular user in a temporary directory with an independent watchdog and a 70-second limit. Repeat `--watch-pid PID` to monitor existing processes and network state. Optional `--vendor-package PATH` assesses a package without opening Installer.

The guard checks for child processes and a CLI control socket while the explicit proxy carries loopback traffic. Coverage includes invalid subscriptions, profile changes, occupied ports, repeated starts and stops, exclusive ownership, loopback traffic, counters, WARP consent and port release. A GitHub-hosted Mac also opens the extracted application, checks its window by process and requests a normal quit. Local integration tests render offscreen. These checks leave app routing, live WARP registration and system approval to a separate [macOS acceptance test](https://github.com/AtomHop/atomhop-cli/blob/v0.1.0-alpha.6/docs/macos.md).

Source is available under the [MIT license](LICENSE). Dependency licenses ship in `Contents/Resources/Core`.
