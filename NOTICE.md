# Verge Flow · 来源与许可

Verge Flow 是独立制作的 Android、iOS 与 HarmonyOS 客户端。应用名称、图标、签名和发布渠道均与上游项目分开。2026-12-13 新增的移动界面、系统服务、桥接代码、测试和构建脚本按 [GPL-3.0-only](LICENSE) 提供，不附带担保。第三方组件、数据和工具保留各自的版权和许可。分发构建物时请同时提供对应版本的完整源码、许可证、修改说明与可用的构建方式。

## 复用与修改

- [Clash Verge Rev 订阅解析模块](https://github.com/clash-verge-rev/clash-verge-rev/tree/ee8f770c9fc2b027406ebf16caf817850d7434a3/crates/clash-verge-subscription) 由上游贡献者提供。来自提交 `ee8f770c9fc2b027406ebf16caf817850d7434a3`，复制到 `verge/clash-verge-subscription` 的三个 Rust 源文件与 Cargo 清单未修改。新建工作区、锁文件及 `verge/flow-bridge`，用于向三端提供链接解析、流量与更新周期等字段。[上游许可证](verge/LICENSE)为 GPL-3.0-only。
- [Mihomo v1.19.35](https://github.com/MetaCubeX/mihomo/tree/af0c8cd6fe314e01cad8bb6bfbe3df717262a1a0) 由 MetaCubeX 和上游贡献者提供。提交 `af0c8cd6fe314e01cad8bb6bfbe3df717262a1a0`，沿用原项目的 protobuf 替换规则。2026-12-13 为并发读写调整了 `log/log.go` 和 `adapter/outboundgroup/selector.go` 的状态访问，并在 `dns/system.go` 加入移动系统地址解析回调。修改已包含在 `native/vendor` 中，[差异文件](patches/mihomo-v1.19.35.patch)供查验，无需重复打补丁。[上游许可证](native/vendor/github.com/metacubex/mihomo/LICENSE)。
- Android 系统接入参考了 [Clash Meta for Android 的 TunService 架构](https://github.com/MetaCubeX/ClashMetaForAndroid/blob/7d82b6ca8f35d16db7b19dcf5d6aded4e5f89088/service/src/main/java/com/github/kr328/clash/service/TunService.kt)。Kotlin 服务、JNI 绑定、SwiftUI 主应用及 Packet Tunnel 扩展由此工程实现。
- Go 依赖及版本由 `native/go.mod`、`native/go.sum`、`native/vendor/modules.txt` 记录。Rust 依赖及版本由 `verge/Cargo.lock` 记录。所用源码和随附声明分别保留在 `native/vendor`、`verge/vendor`。归档不提供纯 Windows 目标需要的 Wintun 动态库。使用 `apple/build-core.sh` 可从源码生成 Apple 平台静态库。
- AndroidX、Compose、Kotlin、Kotlin 协程、OkHttp、Okio 及 Gradle Wrapper 等按各项目许可提供，相关主版本见 `app/build.gradle`、`build.gradle` 和 `gradle/wrapper`。编译工具与系统库的补充声明位于 [licenses](licenses)，包括 Gradle 许可证及 NOTICE、Go 许可证、Rust 标准库版权声明、Apache 2.0 条款和 NDK 工具链声明。Android SDK、NDK、Xcode 等由开发者另行安装。

- 构建 102 加入共享界面文案、按压样式与两种 APK 打包方式。iOS 主应用和扩展共享同一个内核动态框架。Go 的 LZMA 解码依赖及许可见 [ulikunitz/xz](native/vendor/github.com/ulikunitz/xz/LICENSE)。重新压缩脚本可使用 [Python zopfli](https://github.com/fonttools/py-zopfli)，只需在构建环境安装。
- 构建 103 采用 [AndroidX Compose HorizontalPager](https://developer.android.com/develop/ui/compose/layouts/pager) 和 SwiftUI 分页视图完成横滑导航。iOS 26 及以上使用 Apple 提供的 [Liquid Glass](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views) 系统材质。
- 构建 104 移除底栏选中项底色，改进设置开关和无障碍操作。新增运行时文案切换、分组和地区显示词表、双向文字处理以及两端对应的界面测试。底层路由仍按配置中的原始名称匹配。

- 构建 107 增加三端订阅二维码。Android 使用 [ZXing Core 3.5.4](https://github.com/zxing/zxing/tree/zxing-3.5.4/core)（Copyright ZXing authors）及 [AndroidX CameraX](https://developer.android.com/jetpack/androidx/releases/camera) 1.6.0，均按 [Apache License 2.0](licenses/licenses/Apache-2.0.txt) 授权。鸿蒙端的 ArkTS 编码器使用标准 QR Model 2 纠错分组参数，按 ZXing Version 表核对，用 ZXing 进行独立解码测试。iOS 与 HarmonyOS 的图像选择、相机和分享接口由各自系统提供。

## 规则数据

`resources/geoip.metadb.lzma` 和 `resources/GeoSite.dat.lzma` 来自 [MetaCubeX/meta-rules-dat 的公开发布](https://github.com/MetaCubeX/meta-rules-dat/releases/tag/latest)，分别对应 `geoip.metadb` 和 `geosite.dat`。两份内容均用 LZMA 无损压缩，解压后内容未改写，后者调整了文件名大小写。已核对下载时的 SHA-256，固定值见 [data.sha256](data.sha256)。上游链接随版本更新，重建此版本请使用包内快照。

- 上游说明及来源列表在 [meta-README](licenses/geo/meta-README.md)，项目许可见 [meta-LICENSE](licenses/geo/meta-LICENSE)。域名规则来源包括 [v2fly/domain-list-community](https://github.com/v2fly/domain-list-community) 与 [Loyalsoldier/domain-list-custom](https://github.com/Loyalsoldier/domain-list-custom)。
- IP 数据来源包括 [Loyalsoldier/geoip](https://github.com/Loyalsoldier/geoip)，见[项目说明](licenses/geo/geoip-README.md)和[CC BY-SA 4.0 许可](licenses/geo/geoip-LICENSE)。This product includes GeoLite2 data created by MaxMind, available from [MaxMind](https://www.maxmind.com/). 各数据源的适用条件由原作者与发布项目说明。

## 原始订阅模块校验

在 `verge/clash-verge-subscription` 目录执行 `git hash-object <文件>` 可核对原始 Git blob SHA-1。

| 文件 | Git blob |
|---|---|
| Cargo.toml | `2eb137ed7cd32ca1cbcdbe130a3af0eb7b4d0fcd` |
| src/lib.rs | `55b1433f2cb4ce05fe1dac781607436ef5e90acb` |
| src/deep_link.rs | `dc38f3492de130d7a35a43a90dba0b98d667b265` |
| src/error.rs | `b341478725227a442103faa31f0a7a003587cf60` |

上游 GeoIP 说明文档中的 Star History 图表链接已移除令牌参数，来源链接、版权声明和许可条款均保留。
