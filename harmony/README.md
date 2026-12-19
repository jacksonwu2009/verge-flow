# Verge Flow · HarmonyOS 原生版

**简体中文** · [English](README.en.md)

[返回项目首页](../README.md)

**1.0.0-beta.11 · 构建 111 · ARM64 手机和平板 · GPL-3.0-only**

这份工程使用 ArkTS、ArkUI 和 HarmonyOS Stage 模型。编译目标是 HarmonyOS 7.0 API 26，最低版本声明为 HarmonyOS 5.0 API 12。本次运行验证使用了 7.0.0.107 手机模拟器。API 12 至 25、平板和实体手机还没有逐一验证。

## 首页连接状态

构建 111 在电源键旁按剩余宽度优先将连接状态排成一行。字号范围为 16 至 31 fp。用小字号仍放不下时，保留多行空间。

## 先看测试范围

- 构建 110 在 HarmonyOS 7.0.0.107 ARM64 模拟器安装了交付的 Release HAP。验证了从相册识别 Android 和 iOS 生成的 VLESS 节点码，核对了脱敏确认、重新扫描、复制、系统相册保存、分享面板、混合配置选择、返回、冷启动及远程订阅扫码。两张保存的图片分别与 Android 的 REALITY 和 IPv6 节点链接一致。
- 既有版本在 ARM64 模拟器上还验证过本地直连示例、订阅添加和更新、节点切换、规则列表、深浅色、阿拉伯语双向布局、设置开关和底栏滑动。
- 此前 VPN 验证使用的系统镜像缺少 `com.huawei.hmos.vpndialog`，发起 VPN 授权会返回未获授权。应用不会把未授权的会话显示为已连接。
- 此前单独的测试应用使用对应版本的原生动态库，用套接字对模拟 VPN 网卡。已验证三轮启停、DNS 数据包、两条本机测试线路的 TCP 响应、测速和上下行计数。未验证真机授权、系统网卡、其他应用的实际分流、熄屏保活和真实移动网络切换。
- 所有示例都在本地运行。安装包不带测试线路、私人节点或用户订阅。截图里的 Flow Lab 是测试服务器返回的配置名。
- 本项目独立于上游客户端，来源及授权见归档顶层的 [NOTICE.md](../NOTICE.md)。

## 在 DevEco Studio 打开

1. 克隆完整仓库，保留同级的 `native`、`verge`、`locales` 和 `resources`。打开仓库中的 **harmony** 目录，该目录包含 `build-profile.json5`。等待项目同步完成。
2. 首次构建或修改内核后，按[完整构建步骤](#从命令行构建)生成 `entry/libs/arm64-v8a/libvergeflow.so` 并同步规则和翻译资源，再在 IDE 中运行。
3. 在 ARM64 模拟器上可以使用未签名 HAP。连接真机后，按[华为调试与签名说明](https://developer.huawei.com/consumer/cn/doc/app/agc-help-debug-overview-0000001955332054/)配置签名。在 File → Project Structure → Project → Signing Configs 选择工程，配置自动签名或与设备和包名匹配的证书与 Profile。选择真机后运行 entry。华为账号和私钥由开发者自行保管。
4. 当前应用标识为 `app.vergeflow.mobile`。签名需要改包名时，同时修改 `AppScope/app.json5` 和 `entry/src/main/ets/core/Models.ets` 中的 `BUNDLE`，并更新测试脚本中的标识。系统 VPN 扩展和分应用列表使用同一标识。
5. 切勿把开发者证书、私钥、个人 YAML 或订阅地址放进源码归档。调试签名和未签名 HAP 均不用于应用商店发布。

## 使用

1. 从「配置」添加可信订阅、选择文件或粘贴文本。订阅及文件最多 8 MiB。支持 Clash YAML、内核支持的节点链接和 Base64 节点列表。地址默认隐藏，预览只显示主机、端口和字符数。优先使用 HTTPS。粘贴通过系统安全粘贴控件触发。显示订阅地址明文或打开配置文本时会请求窗口隐私保护。
2. 首份配置自动选中。后续轻触配置卡切换。仅想检查程序时可用首页的「仅直连」，它不会提供远程出口。更新某份订阅可点卡片上的刷新按钮。未完成验证的新内容不会替换旧配置。
3. 在「代理」选择手动分组和节点。可单独或整组测速。测速会访问指定网址。配置中的服务商节点名和规则仍使用原始数据。部分标准分组名和地区仅在显示时翻译。
4. 首页可切换规则、全局、直连模式。顶部「VPN」下方显示当前连接状态。分组选择、配置名称和 VPN 连接状态各自独立。轻触电源键启动，首次需要批准系统授权。轻触另一份配置时，已连接的 VPN 会在配置预检通过后自动断开，再用新配置重连。未连接时只切换选中项。更改 DNS、IPv6 或应用范围之前仍需断开。
5. 「分应用代理」支持全部、仅选中和绕过选中。使用 HarmonyOS 的应用包名，每行一个，无需读取整机安装清单。VPN 自身始终排除。权限、系统版本和系统可识别的应用决定实际效果。规则模式会继续按配置匹配线路。
6. 在「设置 → 系统」切换语言或外观。界面含 45 种语言，每种 376 条文案。阿拉伯语、希伯来语、波斯语和乌尔都语支持从右到左布局。系统控件和第三方内容可能使用其他语言。未做全部语言的人工母语校对。
7. 「自动更新」默认关闭。打开后，仅在应用前台且未编辑配置时刷新到期订阅。优先使用服务商的更新间隔，最短一小时，缺省为一天。跳过连接中的配置，失败后至少等待一小时再自动重试。没有注册系统后台定时任务。

## 分享和添加本地 VLESS 节点

打开「配置」，在本地配置卡片上点「分享节点」。只有一个可分享的 VLESS 节点时直接出码。多个时先选一个，返回后可改选。点「复制链接」可以复制 `vless://` 链接，也可保存二维码图片或打开系统分享面板。远程配置仍使用「分享订阅」。

接收端打开「配置 → 扫码添加」，用相机或相册读取单个节点码。确认页默认隐藏用户标识，核对节点名、主机和端口后再确认。确认后按本地节点导入，不会请求订阅服务器。节点链接无法自动更新。若要同步更新，请分享原订阅。

- 导出在本机完成，只包含选中节点的连接参数和节点名。分流规则、DNS、代理组、其他节点和原始 YAML 不会随码发送。导入后的路由取决于接收端的配置。
- 支持使用 UUID 的常见 TCP、WebSocket 和基本 gRPC 组合，包含相应的 TLS、REALITY 和 Vision 参数。要求专用证书、跳过证书验证、依赖前置代理等无法按单节点安全传递的配置会被过滤。仅有不支持的节点时，卡片不显示「分享节点」。较长的链接可直接复制。
- **链接和图片都包含可用的节点凭据。** 只发给可信接收者，留意剪贴板、相册同步及转发风险。节点名也会显示在界面和链接中。请勿在公开渠道发布二维码或截图。

## 订阅二维码

「配置 → 扫码添加」使用 Scan Kit 读取二维码。可在扫描页使用手电筒或点「相册」选一张图片。没有授予相机权限时，仍可使用系统图片选择器。确认页默认只显示协议、域名和端口，点「确认添加」才请求订阅。

远程订阅卡片的「分享订阅」使用本地生成的二维码。分享面板使用临时 PNG，保存图片需要在系统对话框确认。图片包含完整订阅令牌，请妥善保管。没有申请通读图库的权限。模拟器已验证相册扫码、重新扫描、确认下载、生成、保存和打开分享面板，实时取景和手电筒待真机验证。

## 代码结构

| 位置 | 职责 |
|---|---|
| `entry/src/main/ets/pages`、`ui` | ArkUI 四页导航、配置编辑、节点列表、统计图、设置 |
| `entry/src/main/ets/core` | 加密存储、操作状态、语言、应用筛选和系统路由参数 |
| `entry/src/main/ets/tunnel/FlowTunnel.ets` | [VpnExtensionAbility](https://developer.huawei.com/consumer/cn/doc/harmonyOS-guides/net-vpnextension/)、系统网卡和停止流程 |
| `entry/src/main/cpp/bridge.c` | N-API 异步任务、只读请求副本和文件描述符生命周期 |
| `../native` | Go、Mihomo v1.19.35、gVisor 数据包处理、订阅下载和应用私有目录内的 Unix 套接字 |
| `../verge` | Rust 订阅模块、订阅用量和文件名等元数据解析 |
| `scripts`、`toolchain` | 资源生成、编译脚本、OpenHarmony Go 补丁与版权声明 |
| `qa` | 主机测试、独立 ARM64 测试应用、离线测试服务和 HAP 检查 |

敏感索引和配置正文采用 AES-256-GCM 保存，随机密钥放在系统 Asset Store，未启用密钥同步。核心的规则库、远程规则和节点集可能缓存到私有目录。操作记录不保存订阅全文。应用没有开放局域网管理接口。卸载前请单独备份可重新导入的原始配置。

## 从命令行构建

[Go 工具链说明](toolchain/README.zh-CN.md)

已验证 macOS ARM64、DevEco Studio 自带 SDK API 26、Hvigor 6.26.8 和 Python 3。若 IDE 不在默认路径，设置 `DEVECO_STUDIO_HOME` 指向 DevEco-Studio.app 的 Contents 目录。以下命令在本工程目录执行。

完整编译需要本机 Rust 1.96.0 和 Go 1.27.4。若已通过 rustup 安装匹配的 aarch64-unknown-linux-ohos 标准库，可跳过第一条命令。也可设置 `OHOS_RUST_SYSROOT` 指向包含 lib/rustlib 目录的对应标准库根目录。Go 交叉编译需使用支持 openharmony/arm64 的工具链，安装过的工具链可用 `OHOS_GO_HOME` 指定。准备脚本仅在独立目录操作，并校验补丁或标准库压缩包。

```bash
bash scripts/prepare-rust.sh
bash scripts/prepare-go.sh
bash build.sh release
python3 qa/check-hap.py
```

产物为 `entry/build/default/outputs/default/entry-default-unsigned.hap`。检查脚本核对默认包名构建的清单、权限、原生库、离线规则哈希、语言占位符和测试代码隔离。已完成一次完整构建后，仅修改界面或翻译时可用 `VF_SKIP_NATIVE=1 bash build.sh release` 复用本地原生库。

普通 Linux ARM64 c-archive 在此模拟器上曾启动失败。工程使用独立的 OpenHarmony Go 工具链、鸿蒙 NDK 及 Rust OHOS 目标。构建会检查动态库的线程本地存储重定位。归档保留 Go 与 Rust 依赖源码，编译时按锁定版本读取。华为 SDK、Go 和 Rust 编译器不在归档内。

## 复现测试

在中文系统的手机模拟器上，向下滚动「设置」直到「语言」位于屏幕中部。切换到繁体中文再切回简体中文，检查列表保持原位，标题、各行文字和底部标签同步更新。再切换到阿拉伯语，确认布局镜像。选择「跟随系统」后，应回到原来的简体中文布局和滚动位置。

在 macOS 主机执行 `bash qa/test-native.sh` 可运行 Rust 订阅测试、加密存储、错误响应、数据包收发和原有共享内核回归用例。

独立测试应用使用包名 `app.vergeflow.probe`。脚本只在 `../build/harmony/device-test` 生成一次性工程，测试页和模拟网卡不会进入正式 HAP。用 `bash qa/build-device.sh` 构建无网络版本，可验证加密、语言、路由配置、选择节点及 DNS。完整 TCP 测试需在本机另开终端执行 `python3 qa/device/fixture.py`，服务只监听回环地址。请仅对所选的测试模拟器执行以下命令。

```bash
source scripts/toolchain.sh
hdc list targets
# 换成测试模拟器对应的 HDC 标识
DEVICE=127.0.0.1:14647
for p in 45831 45832 45833
do
  hdc -t "$DEVICE" rport "tcp:$p" "tcp:$p"
done
VF_QA_NETWORK=1 bash qa/build-device.sh
hdc -t "$DEVICE" install -r ../build/harmony/device-test/entry/build/default/outputs/default/entry-default-unsigned.hap
hdc -t "$DEVICE" shell aa start -a EntryAbility -b app.vergeflow.probe
```

预期最后显示 PASS 和 192.0.2.25。两路 TCP 分别返回 vf-blue 和 vf-mint。测试完成后关闭本机测试服务，并用以下命令清理本次创建的转发。

```bash
for p in 45831 45832 45833
do
  hdc -t "$DEVICE" fport rm "tcp:$p" "tcp:$p"
done
```

真机应验证两份配置之间的自动断开、重新连接及请求出口，并检查首次同意和拒绝授权、通知区断开、网络切换、长时间后台运行、应用名单、IPv4 与 IPv6、解析行为以及断开后系统路由恢复。请使用自己有权限使用的测试配置。
