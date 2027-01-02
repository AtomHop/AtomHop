# AtomHop for Mac

Pick a pool of servers for your Mac and a separate pool for each agent that needs one. AtomHop checks the available routes and shows the current server, protocol, latency and traffic. Click the menu bar icon to open the main window.

![System Route with sample servers](Docs/Overview.png)

**Development preview 0.1.0-alpha.10** for Apple Silicon on macOS 14 or later. The [Homebrew tap](https://github.com/AtomHop/homebrew-tap) tracks published builds. A commit on main does not update the tap.

## Install the published build

Use an Apple Silicon Mac with Homebrew and the Apple Command Line Tools.

```sh
brew install atomhop/tap/atomhop && atomhop
```

The formula verifies the Swift source and the precompiled Rust library. It compiles the UI on your Mac and links one locally signed app executable. You can use it without Rust, the full Xcode app or a separate AtomHop CLI. Run `atomhop` to open the app again.

## First launch on this branch

1. Read the network access prompt and the [Cloudflare Application Terms](https://www.cloudflare.com/application/terms/). Declining quits AtomHop. Reopening it asks again.
2. If ProxyBridge is missing, accepting opens the original signed **ProxyBridge 4.3.0** installer included in the app. Complete the installation and return to AtomHop. AtomHop reuses an existing signed 4.1.3 installation or a 4.x installation from 4.3 onward, without replacing it. Keep the ProxyBridge graphical interface closed.
3. Approve the network extension and network configuration when macOS asks. The [official macOS guide](https://proxybridge.interceptsuite.com/docs/installation-macos/) explains the system prompts and administrator rights. AtomHop waits up to two minutes for confirmation. The check requests DNS access, uses a single direct rule for AtomHop and closes immediately after confirmation. A failed check keeps the workspace locked.
4. The main switch starts off. WARP registration is deferred until you start routing. If WARP is unavailable, a regular connection to an eligible server can still work. The chosen server remains the exit.

AtomHop checks for existing network clients before activation. Avoid testing on a connection you need for remote access. A later system change or provider update may require renewed approval.

## Set up routes

- **Configuration → Language** follows your first preferred system language by default. Select English or Simplified Chinese to switch immediately. The choice survives relaunch. System Default uses Simplified Chinese for Chinese locales and English for other languages.
- Open **Configuration** and import a local YAML file or an HTTP or HTTPS URL. Use HTTPS for sensitive data. AtomHop reads inline `proxies` entries and ignores imported listeners, groups and routing policy. The [supported transports](https://github.com/AtomHop/atomhop-cli/blob/main/docs/compatibility.md) include AnyTLS, Trojan, Hysteria 2, VMess and VLESS.
- An import merges servers into a shared library. The URL is used once. Reordering or renaming a server preserves its identity. Changing its credentials or transport creates a new entry. Removing a server from Configuration removes it from every pool.
- In **System Route**, drag a server up to include it or down to remove it. The plus and minus buttons do the same. Search and sort by name or latency on every page. Unknown measurements appear last in either direction.
- AtomHop looks for Codex, Claude Code and Antigravity on launch. An unassigned agent uses System Route. Assigning a server gives it a dedicated route for public traffic. Confirm the scope before assigning a shared host such as VS Code. A server can belong to multiple pools.
- Turn on the logo switch to start all routes together. Empty configured pools prevent startup. If every server in a dedicated pool fails, that agent's public requests fail until a member recovers. Choose **Use System Route** to explicitly return to system behavior.
- A green dot marks a verified route. Its gentle pulse respects Reduce Motion. Gray means stopped or checking, and an amber warning marks an unavailable route. A globe with **Follows System Route** indicates an agent without a dedicated pool.
- Close the window to keep routing. Click the menu bar icon to reopen it. Quit AtomHop to stop the session.

![Configuration with sample servers sorted by latency](Docs/Configuration.png)

**Proxy Coverage** affects System Route only. The four positions are Minimal, Balanced, Extended and Full. Balanced is the default. At the first three levels unmatched public requests go direct. Full requires a verified proxy for other public traffic after local exceptions. Private, loopback and link-local destinations stay direct. The bundled rules work offline. The engine periodically checks for validated data updates and keeps the last usable version if an update fails.

<details>
<summary>Dark appearance and first launch</summary>

![System Route in dark mode](Docs/Overview-Dark.png)

![First launch on a Mac without ProxyBridge](Docs/Access.png)

</details>

Screenshots are rendered by the native integration tests using sample data.

## Advanced settings

To add an exception, open **Configuration → Proxy Coverage → Advanced Settings**. The same local rules apply to System Route and dedicated agents. They stay in place when you import more servers or coverage updates. Leave the editor empty if you only need the normal coverage settings.

```yaml
rules:
  - DOMAIN-SUFFIX,office.example.org,DIRECT
  - IP-CIDR,192.0.2.0/24,DIRECT,no-resolve
  - DOMAIN,docs.example.net,PROXY
```

DNS for proxy servers works automatically, including when WARP is off. Imports ignore all DNS settings. A failed or slow system lookup may send the server name to Cloudflare or Google over HTTPS. Use `dns.proxy-server-nameserver` in Advanced Settings to replace this list for all routes. Remove the block to restore the defaults. You can save DNS on its own or alongside `rules`.

~~~yaml
dns:
  proxy-server-nameserver:
    - https://dns.google/dns-query
~~~

Only the first matching rule applies. `DIRECT` uses the system network. `PROXY` uses the current route's own servers. `REJECT` blocks the request. For IPv6 use `IP-CIDR6`. AtomHop warns about `MATCH` and `/0` rules and skips them so the fallback stays intact. The editor checks the draft before enabling Save and points to the first invalid line. Saving checks it again. Invalid edits leave the last valid rules active. Saving or clearing affects new connections.

On a supported Cisco Secure Client or AnyConnect split-include VPN, protected networks, supplemental internal DNS suffixes and the VPN endpoint take precedence over custom rules. A direct connection follows macOS routing. It can still use a regular network when the VPN disconnects. If a destination must only be reachable through a VPN, keep that restriction in your VPN policy. See [routing details](https://github.com/AtomHop/atomhop-cli/blob/main/docs/workspace.md#overwrite-and-vpn-routing).

## Runtime and privacy

Swift calls the shared [Rust engine](https://github.com/AtomHop/atomhop-cli/blob/main/docs/workspace.md) in process. During authorization and routing, a second invocation of the app executable supervises the [official ProxyBridge CLI](https://proxybridge.interceptsuite.com/docs/macos-cli/). macOS manages its system extension. The provider is installed separately in `/Applications/ProxyBridge.app`. Its original installer is bundled unchanged. It is never run at build time.

A verified route means a new HTTPS request succeeded through that route's local listener. Application attribution depends on the process that owns the connection. For public HTTPS connections on TCP port 443, AtomHop can use the visible TLS server name when the provider sends only an IP address. TLS remains end to end. A missing or encrypted server name can still limit domain matching. Validate the application and DNS paths you depend on before relying on them.

The private directory `~/Library/Application Support/AtomHop/State` can contain server credentials and the WARP identity. Protect it and any backups. Quit AtomHop before running `brew uninstall --formula atomhop/tap/atomhop`. Removal keeps this directory and the separately installed provider.

## Build and test from source

On Apple Silicon with Apple Command Line Tools, Python 3 and rustup, start from a checkout with fresh build and dist directories.

```sh
export RUSTUP_TOOLCHAIN=1.90.0
rustup toolchain install 1.90.0 --profile minimal --target aarch64-apple-darwin
bash Scripts/fetch-core.sh build
bash Scripts/build.sh build/core dist
ditto -xk dist/*.zip build/unpacked
bash Scripts/test.sh build/unpacked/AtomHop.app build/core --snapshots build/screens
```

The build verifies the pinned engine source, package checksum, installer identity and macOS assessment. The [desktop workflow](.github/workflows/macos.yml) restores the Homebrew inputs from their archive before linking and testing the app. It checks the packaged window on a hosted Mac. The local integration harness uses a temporary state directory, offscreen rendering and a watchdog. Repeat `--watch-pid PID` to monitor existing network clients during tests.

The tests exercise refusal and relaunch, disabled actions before consent, imports, route membership, sorting, coverage, Overwrite validation and persistence, language selection, cleanup and loopback traffic. They do not install a system extension or register a real device. Complete system approval, actual process and DNS capture, WARP enrollment and recovery checks on an isolated Mac.

AtomHop is available under the [MIT license](LICENSE). See the [ProxyBridge license](Resources/ProxyBridge-LICENSE), [coverage data attribution](Resources/Coverage/NOTICE.md) and the dependency notices packaged in `Contents/Resources/Core`.
