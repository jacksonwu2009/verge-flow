# Verge Flow

**简体中文** · [English](README.en.md)

Android、iOS 与 HarmonyOS 客户端 · 45 种界面语言 · 1.0.0-beta.11 · 构建 111 · GPL-3.0-only

[下载 Android APK](https://github.com/jacksonwu2009/verge-flow/releases/download/v1.0.0-beta.11/VergeFlow-Android-arm64.apk) · [版本说明与 SHA-256 校验值](https://github.com/jacksonwu2009/verge-flow/releases/tag/v1.0.0-beta.11) · [第一次使用](#第一次使用)

此版本提供已签名的 ARM64 安装包，适用于 Android 10 及以上。iOS 和 HarmonyOS 提供源码及构建说明。

本工程面向手机和平板，采用与 Clash Verge Rev 相同的 Mihomo 内核，并复用指定上游提交的 Rust 订阅模块。Android 使用 Kotlin、Jetpack Compose 与系统 VpnService，iOS 使用 SwiftUI、Network Extension 和独立 Packet Tunnel 扩展。Verge Flow 是独立的非官方项目，自带界面、应用标识和图标。项目不提供代理服务或账号。

## 源码和构建

| 平台 | 入口 | 从源码构建 |
|---|---|---|
| Android | [Kotlin 与 Compose](app/src/main) | [Android 构建步骤](#构建-android) |
| iOS / iPadOS | [SwiftUI 与 Packet Tunnel](apple) | [iOS 构建步骤](#搭建-iphone-或-ipad-版本) |
| HarmonyOS | [ArkTS 与 VpnExtensionAbility](harmony/entry/src/main) | [鸿蒙构建步骤](harmony/README.md#从命令行构建) |

三端共享 [Go 内核与桥接层](native)、[Rust 订阅解析](verge)、[语言资源](locales/strings) 和离线规则。请克隆整个仓库。首次构建需在本地生成各平台的原生库。仓库仅提供源码、构建工具和所需资源，发布签名和私人配置由使用者自行保管。测试方法见[本地验收](qa/README.md)，第三方依赖和修改说明见[来源与许可](NOTICE.md)。

## 首页连接状态

构建 111 会根据电源键旁的实际空间调整状态文字大小。英文 Disconnected 优先整行显示。中文「未连接」等较短的标题在空间足够时保留原字号。遇到特别长的译文、窄屏或大字体时，达到最小字号后允许换行，避免截断状态。此调整适用于未连接、正在连接、已连接和正在断开四个状态。

## 配置页入口

构建 108 统一了「添加订阅」「扫码添加」「导入文件」三个入口的图标底色风格和文字颜色。浅色与深色模式下，三个入口使用相同的卡片布局、点击范围和文字样式。

iOS 从相册扫码时直接读取系统选图器交付的图片，在设备上识别二维码。选择单张图片即可，无需授予整个相册的读取权限。

## 分享和添加本地 VLESS 节点

打开「配置」，在本地配置卡片上点「分享节点」。只有一个可分享的 VLESS 节点时直接出码。多个时先选一个，返回后可改选。点「复制链接」可以复制 `vless://` 链接，也可保存二维码图片或打开系统分享面板。远程配置仍使用「分享订阅」。

接收端打开「配置 → 扫码添加」，用相机或相册读取单个节点码。确认页默认隐藏用户标识，核对节点名、主机和端口后再确认。确认后按本地节点导入，不会请求订阅服务器。节点链接无法自动更新。若要同步更新，请分享原订阅。

- 导出在本机完成，只包含选中节点的连接参数和节点名。分流规则、DNS、代理组、其他节点和原始 YAML 不会随码发送。导入后的路由取决于接收端的配置。
- 支持使用 UUID 的常见 TCP、WebSocket 和基本 gRPC 组合，包含相应的 TLS、REALITY 和 Vision 参数。要求专用证书、跳过证书验证、依赖前置代理等无法按单节点安全传递的配置会被过滤。仅有不支持的节点时，卡片不显示「分享节点」。较长的链接可直接复制。
- **链接和图片都包含可用的节点凭据。** 只发给可信接收者，留意剪贴板、相册同步及转发风险。节点名也会显示在界面和链接中。请勿在公开渠道发布二维码或截图。

## 分享和扫描订阅二维码

- 在「配置」中找到远程订阅，点卡片上的「分享订阅」。另一台手机可直接扫屏幕上的码。也可以点「保存图片」，或用「分享二维码」调起系统分享面板。本地文件和文本配置没有订阅地址，不显示这个操作。
- 在另一台设备打开「配置 → 扫码添加」，对准二维码。收到图片时点「相册」，选一张只含一个订阅二维码的图片。没有授予相机权限时仍可从相册导入。
- 识别后先核对域名和端口，点眼睛可查看完整地址。可另填配置名，点「确认添加」后才下载和检查配置。「重新扫描」会放弃当前结果。
- 二维码里是完整的 HTTP 或 HTTPS 订阅地址。地址中的令牌可以让拿到图片的人读取订阅。请只分享给信任的人，注意相册同步和转发。优先使用 HTTPS。二维码不包含当前 VPN 连接状态、本机设置或另存的账号信息。过长的链接或无法可靠生成的二维码请改用原有导入方式。
- 也可识别带 url 参数的 Clash、Clash Verge 和 Verge Flow 导入链接。扫码不会启动浏览器或自动运行二维码里的命令。单个 VLESS 节点单独确认并保存到本地，付款码和配置文件不能作为订阅地址。二维码本身不能证明链接安全或服务可用。

## HarmonyOS 原生版

鸿蒙端使用 ArkTS、ArkUI、VpnExtensionAbility 与共享的 Go / Rust 内核，单独在 DevEco Studio 中打开。请参见[鸿蒙版构建、签名和测试说明](harmony/README.md)。以下安装和升级说明适用于 Android 与 iOS。

## 从构建 101 至 110 升级

从构建 106 起，支持在「配置」页直接切换当前连接。已连接时，轻触另一份配置，应用先检查配置内容，再关闭旧连接，并用所选配置重新连接。原来未连接时只更改选中项。重复点当前配置不会重连。

切换会中断旧连接，下载或通话可能受影响。连接状态以首页和系统 VPN 状态为准。加载较慢时，进度显示在目标卡片内，列表保留原来的滚动位置。配置文件无法读取或解析时，原连接继续工作。Android 在新隧道启动失败且原配置版本仍可用时，会尝试恢复原连接。主动断开或撤销授权会停止这次切换。

GitHub Release 提供标准 ARM64 安装包，直读版可按下方说明自行构建。包名相同且签名兼容时，正常覆盖安装会保留本地配置。先断开 VPN，再覆盖安装。不要卸载旧版或清除应用数据。若有重要配置，请另存原件。

| 安装包 | 适用情况 |
|---|---|
| `VergeFlow-Android-arm64.apk` | 下载量最小。系统安装时会另外解压一份原生库，安装后可能比直读版占用更多空间。 |
| `VergeFlow-Android-DirectLoad-arm64.apk` | 安装后更省空间。系统直接从对齐的 APK 读取原生库，下载量较大。 |

两版功能、规则数据和语言相同。iOS 主应用和扩展都链接同一个 `FlowEngine.framework`，仅在主应用内嵌入一份。两端都保留离线规则，首次部署规则时会校验内容。界面按钮、卡片、分段选项和底部标签切换取消了按下时的灰色水波纹与变暗效果，保留当前选中状态和禁用提示。系统授权框、文件选择器和安全粘贴控件由操作系统绘制。

## 导航与外观

在首页、代理、配置和设置四个主页面上左右滑动，可依次切换到相邻页面。在底部导航栏横向拖动时，手指所指的图标和文字会变色，松开即可直接跳到目标标签。底栏选中项没有独立底色，按住和拖动时也没有灰色遮罩。点按标签仍然有效。首尾页不会循环跳转。纵向滚动和弹窗操作不会触发主页面切换，使用从右到左的语言时标签顺序和滑动方向一起反转。

iOS 26 及以上的浮动底栏、顶部操作区、首页电源键和浮动提示使用 [SwiftUI 原生液态玻璃](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views)。iOS 17 和 18 使用系统材质和实色电源键。开启「降低透明度」后，这些控件使用不透明背景。开启「减弱动态效果」后，首页连接卡片直接切换颜色。

设置页支持点按文字、点按开关和左右拖动。iOS 26 及以上使用系统原生开关，按住或拖动滑块时可以看到液态玻璃效果，外观和动效遵循系统辅助功能设置。Android 和 iOS 17、18 保留等大圆点，直径为 26，轨道为 52 × 32，四周留白为 3（Android 使用 dp，iOS 使用点）。在开关以外的位置滑动仍可滚动和切换页面。

## 语言

默认跟随系统。进入「设置 → 系统 → 语言」后，可按语言原名、当前界面语言中的名称、英文名称或语言代码搜索。选择后立即生效并保留。切回「跟随系统」会按系统语言优先级匹配可用语言，均不匹配时使用英语。简体、繁体分别提供，阿拉伯语、波斯语、希伯来语和乌尔都语使用从右到左布局。Android 13 及以上与系统的单应用语言设置同步。iOS 自选语言优先于系统偏好。

三端共用 [语言列表](locales/strings/languages.json) 和 `locales/strings/<语言代码>.json`。切换语言不联网，不改写已有配置、规则、服务商数据、节点名和分组名。共享字典含每种语言 374 条界面文本，系统弹窗由系统翻译。译文未经所有语言的母语使用者逐条审校。

已有的日志、示例名称和生成的分组名会跟随语言切换。应用会在显示和搜索时翻译[词表](locales/strings/display.json)中可识别的通用分组和地区名。原始名称仍可用于搜索、选择节点和匹配路由。阿拉伯语等界面会单独处理嵌入拉丁字母标识中的地区名，保持编号顺序。自定义名称、规则内容和编辑器中的原始配置可能包含其他语言。语言选择器会显示各语言的自称。

## 第一次使用

1. 在「配置」中选择「添加订阅」或「导入文件」。可粘贴可信服务商提供的 Clash YAML 订阅地址，也可导入文件或在「文本」页粘贴 YAML、节点分享链接或兼容的 Base64 节点列表。文件和订阅上限为 8 MiB。很长的文本请用文件导入。
2. 第一份配置会自动选中。后续添加的配置可轻触卡片切换。已连接时会自动断开并使用新配置重连。在「代理」里选择手动分组和节点，按需测速。远程节点集在启动内核时加载。
3. 回到首页选择规则、全局或直连，轻触电源按钮并同意系统 VPN 授权。规则模式按顺序匹配，全局模式由「全局代理」组选路，直连模式通过本机网络发送。仅切换节点或路由模式时，已建立的连接默认保留原路由，可在设置中开启「切换时关闭旧连接」。切换整份配置时始终重建连接。
4. 点「实时流量」可查连接、路由和流量并关闭连接。点「分流规则」可按关键词搜索。在配置卡片中可以更新、编辑、添加优先规则和删除。更新失败会保留上一份通过解析的配置。运行中更新的内容需要重新连接后生效。
5. 没有订阅时可在「添加配置 → 文本」选择「填入直连示例」。它只用于验证配置与启动流程，所有请求走直连。模拟器上的 iOS 电源键运行内核自检，不会建立系统 VPN。

### 验证订阅

- 在「配置 → 添加订阅」中可点「填入测试地址」。只有按「导入配置」才会向 httpbingo.org 请求公开示例。预期为 0 个节点和 1 条直连规则，点击该卡片的刷新按钮可单独验证更新。完成后可以删除。示例不包含私人信息。
- 导入自己的链接时先核对域名和字符数。Android 支持系统分享、剪贴板里的网页链接和多地址选择。在脱敏的添加页可以截图，点眼睛打开原文时会启用录屏保护。请勿公开完整订阅地址或二维码。
- HTTP 401 或 403 表示请求被拒绝。如果服务返回令牌错误，先核对同一条订阅能否在同一网络单独更新。部分服务会缓存错误，导入界面会标明识别到的缓存。后台刷新失败会保留旧配置。可用的旧节点不代表订阅刚刚更新成功。
- 需要迁移现有节点时，可从手机上的其他客户端导出分享链接，在「添加订阅 → 文本」中粘贴。通过文本导入的配置不会随服务商自动刷新。
- 如果需要使用 YAML 内的 DNS 分流，保持应用 DNS 设置为空。显式配置的 `system` 会对 A 和 AAAA 查询调用系统解析器。访问私有 DNS 仍需要当前网络或已配置的路由能够到达它。

| 能力 | Android | iOS / iPadOS |
|---|---|---|
| 最低系统与架构 | Android 10，arm64-v8a | 17.0，ARM64 真机与 Apple 芯片模拟器 |
| 连接 | 用户授权、前台服务、通知断开 | 主应用与 Packet Tunnel 扩展，需要相同团队签名和 App Group |
| 自动化 | 可选开机解锁后尝试连接、系统常开 VPN 设置 | 可选按需连接，手动断开会暂停按需连接 |
| 分应用 | 可仅代理或排除指定应用，按系统可见性识别包名 | 此版本采用设备级隧道，不提供分应用清单 |
| 更新 | 手动、JobScheduler | 手动、回到前台检查、BGAppRefreshTask |
| 通用 | 订阅用量与到期、测速与排序、活动连接、规则、DNS、IPv6、深浅色 | 同左，模拟器仅测试应用和内核 |

自动刷新依赖系统调度、网络和电源条件，无法保证精确定时。服务端未提供用量或到期时间时不构造这些数据。

## 搭建 iPhone 或 iPad 版本

在 Apple 芯片 Mac 上安装带 iOS 26 或更新 SDK 的 Xcode、Go 和 Rust。先按下方命令生成 ARM64 静态库，再打开 [VergeFlow.xcodeproj](apple/VergeFlow.xcodeproj)，选择共享方案 `VergeFlow`。使用模拟器时只需为 `iphonesimulator` 构建原生库。

**首次真机安装需要有效的 Apple 开发签名与对应能力。** 未签名的真机构建无法直接安装。建议使用 Xcode 自动签名。

1. 登录具有相应权限的 Apple Developer 团队。在 [apple/Config.xcconfig](apple/Config.xcconfig) 将 `FLOW_BUNDLE_ID` 改成团队可用的唯一反向域名，例如 `com.example.myflow`。本例产生主应用 `com.example.myflow`、扩展 `com.example.myflow.Tunnel` 和共享容器 `group.com.example.myflow`。不要在项目中硬编码证书、私钥或凭据。
2. 在主应用 `VergeFlow` 与扩展 `FlowTunnel` 的 Signing & Capabilities 里选择相同的 Team，并使用自动签名。两个目标都需启用 Network Extensions 下的 Packet Tunnel，且 App Groups 勾选同一个上述共享容器。在开发者后台注册并关联两个 App ID 与该 App Group。工程的 entitlements 已使用同一变量，主应用已声明 Background fetch。若 Xcode 对测试目标提示签名，也为 `FlowUITests` 选择同一团队。
3. 接入并信任 iPhone 或 iPad，按系统提示启用开发者模式，选择真机和 `VergeFlow`，按 Run。首次连接时允许系统添加 VPN 配置。签名须覆盖主应用、嵌入的 FlowEngine.framework 和扩展，单独给 IPA 外层添加签名无法授予扩展能力。
4. 实机复测时先使用可控配置。检查系统 VPN 图标、DNS 和实际请求，再测锁屏、Wi‑Fi 与蜂窝切换、撤销授权、按需连接、内存压力，以及停止后原网络能否恢复。

参考 [Apple 的 Packet Tunnel Provider 接口](https://developer.apple.com/documentation/networkextension/nepackettunnelprovider)、[配置 App Groups](https://developer.apple.com/documentation/xcode/configuring-app-groups) 和 [Apple 开发者能力列表](https://developer.apple.com/help/account/reference/supported-capabilities-ios/)。

### 从命令行构建 Apple 版本

验证环境为 Xcode 27.2、Go 1.27.4 和 Rust 1.96.0，最低部署目标为 iOS 17.0。模拟器需要匹配的 iOS 运行时。在工程根目录执行以下命令。

```sh
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
bash apple/build-core.sh
bash apple/build-release.sh
```

这两个构建脚本均可只传 `iphoneos` 或 `iphonesimulator`。修改 Go、C 或 Rust 后需重新运行 `build-core.sh`。输出位于 `build/apple/Build/Products` 下的 `Release-iphoneos` 和 `Release-iphonesimulator` 目录。在模拟器构建完成后，可运行 `bash apple/Launch-Simulator.command` 创建或复用专用模拟器并启动应用。

## 构建 Android

本次使用 macOS ARM64、JDK 25、Android SDK Platform 37.0、Build Tools 36.0.0 / 37.0.0、NDK 27.1.12297006、Gradle Wrapper 9.4.1、AGP 9.2.1、Go 1.27.4、Rust 1.96.0 和 Bash。目标 API 为 36。原生构建脚本支持 macOS 或 Linux 的 SDK 目录结构。设置 `JAVA_HOME` 和 `ANDROID_HOME`，确保 `java`、`go`、`cargo` 在 PATH 中。将 NDK 装在 `$ANDROID_HOME/ndk/27.1.12297006`，或用 `ANDROID_NDK_HOME` 指定路径。首次 Gradle 同步需要下载 Gradle、Google Maven 和 Maven Central 依赖。

```sh
rustup target add aarch64-linux-android
./gradlew :app:assembleDebug :app:testDebugUnitTest :app:lintRelease
./gradlew :app:assembleRelease
```

在 Android Studio 打开工程根目录也可构建。`preBuild` 自动执行 [native-build.sh](native-build.sh)，使用本地 vendor、cmfa 与 with_gvisor 构建并链接原生内核。修改普通第三方依赖后请手动执行一次 `bash native-build.sh`，或让 Gradle 重新执行任务。不要直接用 `go mod vendor` 覆盖已合入的补丁。

- 调试版本为 `app/build/outputs/apk/debug/app-debug.apk`。
- 发行版本为 `app/build/outputs/apk/release/app-release-unsigned.apk`。用自己的 Android 发布密钥签名。可在 Android Studio 中选择 Generate Signed App Bundle or APK，或用 SDK 的 `apksigner`。代码库不含交付 APK 的私钥。
- Android 只接受相同包名且签名相容的覆盖更新。若想保留交付版同时测试自己签名的版本，可在 `app/build.gradle` 的调试构建中设置独立 `applicationIdSuffix`。修改时还要检查深链和测试脚本使用的包名。

### 生成两种 Android 包

不传参数时优先缩小下载量。以下命令可分别保留两个未签名的 Release 包，请先按上文配置开发环境。

```sh
./gradlew :app:assembleRelease
cp app/build/outputs/apk/release/app-release-unsigned.apk download-unsigned.apk
./gradlew -PflowDirectLoad=true :app:assembleRelease
cp app/build/outputs/apk/release/app-release-unsigned.apk direct-unsigned.apk
```

交付版还在签名前使用 Zopfli 重新压缩 ZIP 中适用的条目并逐项核对。此步骤不改变解压内容或条目的存储方法。以下示例依赖 Python 3.9+ 和 SDK Build Tools，使用自己的发布密钥签名。替换文件名即可用于另一版本。

```sh
python3 -m venv .venv
.venv/bin/python -m pip install zopfli==0.2.3.post1
.venv/bin/python qa/compact.py download-unsigned.apk compact.apk --cache build/deflate
zipalign -P 16 -f 4 compact.apk aligned.apk
apksigner sign --ks YOUR_KEYSTORE --out signed.apk aligned.apk
apksigner verify --verbose --print-certs signed.apk
zipalign -c -P 16 4 signed.apk
```

## 内核、测试和数据

- `native` 承担配置校验、路由、测速、统计和 IP 数据通路。Android 通过系统提供的 TUN 文件描述符，iOS 通过公开的 `packetFlow` API 与有界队列传递 IP 包，两者均使用 gVisor。应用不启动本地 HTTP 控制面板。
- `verge` 中的 Rust 组件解析 Verge 订阅链接、文件名、用量和更新周期。可通过 `clash://install-config`、`clash-verge://install-config` 和 `vergeflow://import` 从其他应用发起导入，参数 `url` 与可选的 `name` 应经过 URL 编码。打开链接后仍需用户确认。
- 已内置 GeoIP MetaDB 与 GeoSite 基础数据，在项目根目录用 `python3 qa/verify-rules.py` 校验解压后的内容。指定其他格式的 GEO 数据、ASN 数据和远程 provider 仍可能需要联网。如主动更新内置文件，需同步检查两端资源长度校验、文件哈希和许可。
- 支持内联和 HTTP(S) 的节点或规则 provider。外部文件型 provider 需先合并到配置或改成远程资源。远程资源缓存位置由程序生成。未指定下载代理时使用 DIRECT 获取资源。启动时缺少必需的远程节点或规则集会报错。分组筛选后为空时默认拒绝通过该组转发，显式 `empty-fallback` 以配置为准。
- 部分桌面字段会忽略，例如 LAN 监听、代理端口、外部控制器、外部 UI、桌面 TUN、脚本和自定义证书。设备的 VPN、IPv6、DNS 和模式由移动端控制。DNS 覆盖是对内核解析器的设置，不能阻止第三方应用自行使用加密 DNS。仅导入信任的配置，优先使用 HTTPS。iOS 的明文请求受系统网络策略限制。
- Android 的配置正文与索引通过 Android Keystore 保护的 AES-GCM 密钥加密，iOS 真机通过 App Group 与首解锁后可访问的数据保护保存。两端都排除系统备份。内核另有本地 provider 缓存，可能包含节点信息，未逐文件额外加密。事件列表仅保存在内存中。测速会通过相应节点访问用户选择的地址，默认请求 `https://www.gstatic.com/generate_204`。
- [测试说明](qa/README.md)提供本地回环服务器、独立 Android 测试应用、iOS XCUITest 和原生测试方法。测试材料只放在源码中。依赖来源、修改、许可和原始文件哈希见 [NOTICE.md](NOTICE.md)。
