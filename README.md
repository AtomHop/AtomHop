# AtomHop for Mac

在一个菜单栏应用里导入节点、选择线路、查看流量，或让指定应用使用代理。窗口和菜单使用 SwiftUI 与 AppKit，网络由应用内的 [AtomHop CLI](https://github.com/AtomHop/atomhop-cli) 提供。无需单独运行终端，也无需创建 TUN。

**0.1.0-alpha.4 预览版** 适用于 Apple Silicon、macOS 14 及以上。默认停用代理，首次启动不会安装扩展、注册 WARP 或更改系统代理。

![网络概览](Docs/Overview.png)

<details>
<summary>菜单栏与深色模式</summary>

<img src="Docs/Menu-Dark.png" width="354" alt="菜单栏快捷面板">

![深色模式](Docs/Overview-Dark.png)

</details>

图中使用集成测试的示例数据。真实界面只展示内置 CLI 返回的状态和流量。

## 安装

**优先在本机编译。** 当前桌面预览包只有本地签名，未取得 Developer ID 签名和 Apple 公证。我们的 Gatekeeper 分发评估未通过。[Apple 的安全说明](https://support.apple.com/102445)解释了 macOS 为什么可能阻止下载的应用。不要关闭 Gatekeeper。ProxyBridge 的官方签名仅覆盖它自己的应用和扩展。

在装有与系统匹配的 Xcode Command Line Tools 的 Mac 上，通过 [AtomHop Tap](https://github.com/AtomHop/homebrew-tap) 编译 Swift 界面并内置校验过的 CLI。也可以使用下方的[源码构建命令](#构建与测试)。

```sh
brew install atomhop/tap/atomhop-local
atomhop-local
```

如需**直接下载预览包**，以下 Cask 会下载桌面 ZIP，并引入独立签名的 [ProxyBridge](https://formulae.brew.sh/cask/proxybridge) 依赖。Cask 安装成功不能保证系统允许打开预览包。如果已有手动安装的 ProxyBridge，请勿强制覆盖。

```sh
brew install --cask atomhop/tap/atomhop-desktop
```

也可以从 [GitHub Releases](https://github.com/AtomHop/atomhop-desktop/releases/tag/v0.1.0-alpha.4) 下载 ZIP 和校验文件，在同一目录中运行 `shasum -a 256 -c AtomHop-v0.1.0-alpha.4-macos-arm64.zip.sha256`，解压后只得到 `AtomHop.app`。显式代理无需 ProxyBridge。两个安装方式共享本机配置，请只打开一个版本。

## 使用

1. 在「网络概览」选择 YAML 或 HTTPS 订阅。来源须提供独立的 `proxies` 列表。支持范围见 [CLI 兼容表](https://github.com/AtomHop/atomhop-cli/blob/v0.1.0-alpha.4/docs/compatibility.md)。只导入节点，不继承订阅里的端口、接管或分流规则。导入失败保留上次成功配置。更新时请停止代理，重新导入。
2. 打开右上角开关。默认只监听 `127.0.0.1:17897`，支持 HTTP CONNECT 和 SOCKS5。在「设置」中可更换端口。回环、私网和链路本地直连。未验证出可用线路时拒绝公网连接。
3. 在「代理线路」搜索节点或协议。自动模式按后台探测结果选路。手动选择会锁定出口，只有新连接验证通过才更新当前线路。已建立的连接可继续使用原路径。
4. 需要时在「设置」中开启 WARP。首次注册前必须同意 [Cloudflare 条款](https://www.cloudflare.com/application/terms/)。WARP 改变到达节点的入口，最终出口仍为所选节点。自动模式下注册或握手失败时继续尝试普通入口。
5. 关闭窗口后继续驻留菜单栏。线路就绪且所请求的规则已加载时，仅图标中心亮橙色。选择「退出 AtomHop」会停止此窗口拥有的服务。快捷键为 ⌘O 导入、⌘K 启停、⌘0 打开主窗口、⌘, 设置和 ⌘Q 退出。

## 指定应用

停止代理，在「应用接管」选择应用或输入准确的进程名。首次添加默认试用 30 秒。启动前可选择 10、30、60、120 秒或持续运行。计时从规则加载完成开始，试用结束后本次代理也停止。

- 需要 [官方 ProxyBridge CLI](https://proxybridge.interceptsuite.com/docs/macos-cli/) 4.3 或更高的 4.x，位于 `/Applications/ProxyBridge.app`。直接下载或本地构建的用户可在设置中主动下载 4.3.0 安装器。程序验证固定 SHA-256 和 macOS 的安装包评估结果，安装需本人确认。
- 首次启用需要在 macOS 中批准 **ProxyBridge** 的系统扩展和网络配置。它会作为单独的系统组件可见。日常操作都在 AtomHop 完成，不要同时打开 ProxyBridge 图形界面。官方 CLI 会关闭它自己的 DNS 代理。系统 DNS 仍可能独立发送。
- 仅选择 1 到 32 个确切的应用标识或进程名。同名进程可能共用规则，辅助进程须单独添加。应用规则对 TCP 22、回环、私网和链路本地保留直连。规则加载成功只说明组件已响应，须再用目标应用建立新连接验证真实路径。
- 已在使用其他网络管理器时请先用显式代理。检测到冲突会拒绝接管，但无法识别所有客户端。请勿在依赖同一条网络维持远程管理的机器上试用。不要强行退出官方组件。异常断电、强杀或清理未确认时，应在系统网络设置与 ProxyBridge 中复核残留状态。

## 本机数据

应用将设置和节点凭据放在 `~/Library/Application Support/AtomHop/State` 私有目录，内含明文节点配置和可能存在的设备密钥。不要分享或提交此目录。HTTPS 地址仅经标准输入交给 CLI，用于本次下载。上限为 4 MiB，拒绝跳转。接管组件只接收临时应用规则与本机 SOCKS 地址。代理端口无额外认证，同一台机器的其他用户也能连接。

卸载请先正常退出，然后执行 `brew uninstall --cask atomhop-desktop` 或 `brew uninstall atomhop-local`。保留配置、设备身份和可能被其他软件使用的 ProxyBridge。

## 构建与测试

从本仓库根目录开始，使用新的 `build` 和 `dist` 目录。

```sh
bash Scripts/fetch-cli.sh build
bash Scripts/build.sh build/atomhop-v0.1.0-alpha.4-macos-arm64 dist
ditto -xk dist/*.zip build/unpacked
bash Scripts/test.sh build/unpacked/AtomHop.app --snapshots build/screens
open build/unpacked/AtomHop.app
```

构建时固定 CLI 版本及摘要，核对解包文件和签名，只添加 Apple Silicon 客户端、CLI 与许可文件。CI 从校验通过的主干产物发布预览版，不会将测试程序、演示数据或第三方系统扩展打入应用。

测试使用普通用户、临时目录、独立看护和 70 秒截止时间。可追加多个 `--watch-pid PID`，仅检查这些进程和网络状态。可选的 `--vendor-package PATH` 只评估指定安装包，不打开安装器。测试覆盖错误订阅、配置变更、端口冲突、重复启停、实例互斥、回环请求及流量统计、WARP 授权提示和关闭后的端口释放。GitHub 托管的 Mac 还会直接启动解压后的主程序，按进程校验窗口并请求正常退出。本机测试仅离屏渲染。以上测试均不会接管应用、注册真实 WARP 或代替首次系统授权。真实接管验收步骤见 [CLI 的 macOS 文档](https://github.com/AtomHop/atomhop-cli/blob/v0.1.0-alpha.4/docs/macos.md)。

源码使用 [MIT 许可证](LICENSE)。各依赖许可随应用保存在 `Contents/Resources/CLI`。
