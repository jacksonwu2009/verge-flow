# 本地验收

**简体中文** · [English](README.en.md)

[返回项目首页](../README.md)

本目录只用于测试。不要把测试配置用于日常联网，最后一条规则会拒绝其他流量。服务器均绑定 Mac 或开发机的 `127.0.0.1`，回环节点只生成固定的测试响应，不向外部转发。测试 APK 的包名为 `app.vergeflow.check`。示例密码与临时自签名证书仅用于本机测试，不是任何真实服务的凭据。以下命令都从工程根目录运行。

## 不依赖设备的测试

在 Apple 芯片 Mac 上安装 Xcode 命令行工具、Go 和 Rust。运行 Android 测试还需准备 [Android 构建环境](../README.md#构建-android)。

```sh
python3 qa/verify-rules.py
python3 qa/verify-languages.py
(cd verge && cargo test --workspace --offline --locked --release)
bash qa/build-host-bridge.sh
(cd native && go test -p 4 -mod=vendor -trimpath -tags cmfa,with_gvisor -race -timeout 3m -v -count=2 .)
./gradlew :app:testDebugUnitTest :app:lintRelease
```

主机测试脚本用 Xcode 链接工具从 Rust 产物生成仅含原生代码的静态库，写入 `build/cgo/macos/`。修改 Rust 代码后请重新运行该脚本。

Go 测试会临时创建独立数据目录，向共享的 packetFlow 数据路径送入 IPv4、TCP 与 DNS 报文，验证响应和节点切换。覆盖 YAML 锚点、远程资源、节点列表、隐私、默认回退和并发选择等场景。它无法代替 iOS 设备实际的系统授权、路由和切网。

## 启动回环服务

需要 Python 3、OpenSSL 和 Bash。在一个终端执行 `bash qa/serve.sh`，等待两条 READY。另开终端运行下方测试。脚本创建临时 TLS 密钥、证书和 `qa/sample.yaml`。按 Ctrl-C 正常退出将清理临时 TLS 材料。

| 场景 | Android 官方模拟器 | iPhone 模拟器 |
|---|---|---|
| HTTP 节点 A / B 与 Trojan TLS 节点 C | `http://10.0.2.2:18080/sub` | `http://127.0.0.1:18080/sub?ios` |
| 延迟测试地址 | `http://10.0.2.2:18080/direct` | `http://127.0.0.1:18080/direct` |
| 动态节点、规则集、GeoIP 和 GeoSite | `http://10.0.2.2:18084/config` | `http://127.0.0.1:18084/config?ios` |
| 测试拒绝与脱敏 | `http://10.0.2.2:18080/denied` | `http://127.0.0.1:18080/denied` |
| 返回网页 | `http://10.0.2.2:18080/broken` | `http://127.0.0.1:18080/broken` |
| 显式系统 DNS | `http://10.0.2.2:18084/system` | `http://127.0.0.1:18084/system` |

`/denied` 应报告 HTTP 403 和令牌被拒绝，不能显示服务端回显的 `NEVER-ECHO-FIXTURE`。`/broken` 应报告拿到的是网页。导入 `/system` 后在 Android 连接 VPN，用下文的 Probe 测试命令将 `load` 换成 `system`，观察 `system=127.0.0.1`。这个测试只查询 `localhost`，无法证明私有 DNS 在实际网络中可达。

节点实际监听 TCP 18081、18082、18443，模拟 DNS 与回显服务使用 UDP 18085 和 18086。`192.0.2.1` 用作保留测试目标。服务端 `qa/version.txt` 不存在或为 `1` 时，订阅用量为 3.0 GB / 10.0 GB。写入 `bad` 后手动更新应提示错误且继续沿用已有配置。写入 `2` 更新应显示 5.0 GB / 10.0 GB。完成后恢复为 `1` 再运行自动测试。这里的数值与本机回环延迟均不代表公网服务。

## Android

使用空白的英文 Android 16 ARM64 官方模拟器。不要使用个人工作设备。准备好 JDK 和 Android SDK 之后，在第二个终端执行以下命令，序列号以 `adb devices` 为准。

```sh
export ANDROID_SERIAL=emulator-5554
bash qa/android-smoke.sh /path/to/VergeFlow-Android-arm64.apk
```

脚本仅连接指定模拟器，安装客户端和独立测试应用，在测试配置下依次拒绝与允许 VPN 授权、允许通知、确认节点集加载与分流、检查 HTTP、UDP、DNS、7890 本地端口、切换动态节点、检查断开与直连恢复。脚本不主动删除已有应用。系统弹窗文字或权限状态不同可能需要按设备实际文案修改 `android.py`。输出截图位于工程目录的独立 `build-qa.*` 目录。如 SDK 路径不同，可传入 `ANDROID_JAR` 和 `ANDROID_BUILD_TOOLS`。

脚本还会导入第二份测试订阅。先验证离线切换没有启动服务，再连接，并通过独立应用依次确认请求命中 A、B、A 三个预期结果。切换前后配置卡片的纵向位置应相同。单元测试 ProfileSwitchTest 覆盖切换失败、恢复失败、等待确认和主动停止。

进一步手测可以导入第一行的静态订阅，改成表中本地测速地址，选择节点并在模拟器上运行以下命令。

```sh
adb shell am start -n app.vergeflow.check/.Probe --es op load --ei nonce 401
adb logcat -d -s FlowProbe:I
```

期望最新一行包含 `vpn=true` 及所选节点字母和 `/load`。将操作改为 `hold` 会挂起约 10 秒，切回客户端可在「实时流量」中单独关闭该连接，再发一个 `load` 请求应仍有响应。验证分应用时分别排除和仅选 Flow QA，重连后再用 `direct` 确认 `vpn=false` 和 `vpn=true`。连接测试期间不要使用此模拟器处理真实业务。

### Android 键盘与搜索

在简体中文的 Android 16 竖屏测试模拟器上启用底部软键盘。启动上面的回环服务，导入并选中 `http://10.0.2.2:18080/sub-keyboard`，设置 `ANDROID_SERIAL` 和临时目录 `FLOW_QA_OUT`。在首页执行 `python3 qa/input-android.py`。脚本检查搜索、筛选、清空后三次列表下缘是否贴合键盘，以及输入配置名称时导入按钮是否完整可见。可用放大字体和较短的屏幕再测一遍。

### Android 取消编辑

上面的输入测试还会在「文本 → 配置内容」里输入临时内容，键盘展开时点右上角的关闭按钮。回到添加配置页，名称应保留，再次打开编辑框应为空。系统返回应只关掉当前一层。

保留系统动画并录屏。分别使用关闭按钮、点击空白处和系统返回退出「添加配置」。逐帧检查窗口和背景遮罩是否同时消失，配置列表应保持原位。原文窗口受隐私保护，录屏可能显示黑色，关闭后应直接恢复脱敏的表单。不要在录屏中使用真实订阅。

### Android 订阅刷新

1. 在专用模拟器上添加一份本地配置，再导入上表的静态订阅。选中该订阅并连接 VPN。打开「配置」，记下两张卡片的位置。
2. 将 `qa/version.txt` 设为 `bad`，点击右上角刷新。确认原配置、流量、节点选择和连接保留，点击「更新失败」可查看原因。只有一个订阅时应直接报告错误。用表中的本地测速地址测速，确认延迟结果不会清除订阅错误。
3. 改为 `2`，点击卡片的刷新按钮。确认流量变为 5.0 GB，失败标签消失，重启应用后仍保持成功。交换两个按钮的测试顺序并重复，结束后恢复 `1`。
4. 对比刷新前、请求期间和结果出现后的录屏。慢请求只在所点按钮内显示进度，标题下方不增加进度行。内容行数不变时，两张卡片都应留在原位。

## HarmonyOS

在专用模拟器上安装主应用，启动上方回环服务，用 `hdc -t "$DEVICE" rport tcp:18080 tcp:18080` 将测试端口映射到主机。`DEVICE` 是该模拟器在 `hdc list targets` 中的标识。无需连接 VPN。

1. 导入 `http://127.0.0.1:18080/sub-keyboard-harmony`，在代理页搜索 `0`。列表应紧贴软键盘，收起后底栏恢复，搜索词保留。在添加和编辑配置时检查地址、文本、名称、优先规则，确认输入光标和操作按钮同时可见。
2. 导入 `http://127.0.0.1:18080/sub-retry/harmony-1`。单独刷新该条目，重启后应能查看 HTTP 503。重试后用量应从 3 GB 变为 5 GB，失败标记消失。再点两次右上角刷新，依次应有 1/2 和 2/2 成功。两次都应保留卡片位置。重复测试时换一个新后缀。
3. 用 `hdc -t "$DEVICE" fport rm tcp:18080 tcp:18080` 清理本次映射。

### 鸿蒙取消编辑

1. 用直连示例把配置列表填到超过一屏，滚到底部并记下最后一张卡片的位置。依次打开右上角「＋」、卡片编辑和优先规则，分别用左上角返回和系统返回取消。
2. 再打开「＋」，在名称框调出键盘后直接点左上角返回。逐帧检查列表出现时卡片就在原位，收起键盘时也不跳到顶部。
3. 只用示例数据录制从本地配置编辑页返回的过程。录屏中受保护的黑屏应直接切换到列表，不能短暂显示编辑内容。最后从「＋」导入一份新示例，确认新卡片在顶部可见。

## iOS

单独检查刷新时，在空白模拟器上运行 `FlowUITests/testRefreshRecovery`。回环服务的每个 `/sub-retry/` 地址依次返回正常配置、HTTP 503、新配置、无效文件和恢复后的配置。测试覆盖重启后查看错误、单条重试、批量重试和部分成功。

打开模拟器软键盘后，运行 `FlowUITests/testSubscriptionKeyboard` 检查地址显隐、继续输入和导入按钮的位置。用例在键盘展开时取消编辑，检查键盘和弹窗关闭、配置页仍选中、右上角「＋」可用，重新打开时没有保留草稿。另用示例配置录制点取消和下拉关闭的过程，逐帧确认背景平滑恢复、卡片位置不变。

在 Xcode 中创建一个空白的 iPhone 模拟器。用 `xcrun simctl list devices available` 取得该模拟器的 UDID，确保配置为空。先[构建模拟器原生库](../README.md#从命令行构建-apple-版本)，再启动回环服务并执行以下命令。

```sh
export FLOW_SIMULATOR_ID="替换为测试模拟器的 UDID"
bash qa/ios-smoke.sh
```

脚本依序执行六组 XCUITest。它们共享同一个模拟器的测试配置，顺序涉及节点选择、重启与刷新、延迟测试与无效订阅、离线示例导入、远程节点集与规则集、订阅拒绝与错误信息脱敏、切换语言与重启恢复。每组有独立的 `.xcresult` 和日志。用 Xcode 打开结果查看截图。也可传入 `FLOW_DERIVED_DATA` 和 `FLOW_TEST_RESULTS` 使用指定绝对路径。重新从头执行请使用一个新的空白测试模拟器，避免重名配置。

在另一台空白模拟器上可单独运行 FlowUITests/testProfileSwitch，继续使用上述本地服务。在 Xcode 的测试导航器运行这个用例，或沿用 ios-smoke.sh 中的 xcodebuild 命令并只选择该用例。它验证两份配置之间的选中状态、重复点按、卡片位置以及重启后的选择。不要与其他用例共用已有配置。系统 VPN 的断开与重连仍须用已签名真机测试。

真机签名后请用可从设备访问的自有服务测试。表中地址仅适用于本地模拟器。

## 主页面滑动和系统设置

在已安装待测版本的 Android 13 或以上专用竖屏模拟器上运行下列命令。请选择测试用的 ANDROID_SERIAL，先断开 VPN。可用 1080 × 2400 的设备和默认字体大小复现。脚本在简体中文、阿拉伯语中检查整页滑动、首尾边界、底栏拖动、标签点选、纵向滚动、系统分组和返回键。简体中文另检查打开语言页后横滑不会切换主页面。结束时恢复原来的应用语言。

```sh
export FLOW_QA_OUT="$(mktemp -d)"
python3 qa/tabs-android.py
```

在 Xcode 中选择使用「跟随系统」的专用 iPhone 模拟器，运行 FlowUITests 中的以下用例。它们不需要外部订阅。

| 测试 | 检查项 |
|---|---|
| `testTabNavigation` | 连续翻页、边界、竖向滚动、底栏跨页拖动、点按和单一选中状态 |
| `testRightToLeftTabs` | 阿拉伯语的标签顺序、滑动方向、目标位置及设置页截图 |
| `testNavigationAndSheets` | 语言详情页、边缘返回、添加配置弹窗中的横向手势 |
| `testLanguageBackKeepsHeadersInteractive` | 两次进入「语言」原样返回，检查设置、首页和配置页的顶部按钮，验证从详情页直接切换标签后没有残留导航栏 |
| `testLanguageKeepsSettingsPosition` | 在可滚动的 iPhone 设置页切换到繁体中文，再恢复跟随系统。检查「语言」行的位置、文字、所选标签和顶部按钮 |
| `testBottomClearance` | 设置页滚到底后「关于」行完整露出，并可点击进入 |

在运行 iOS 18 的 iPhone 13 上，用已签名构建和测试配置连接 VPN。打开「设置 → 语言」，不改语言直接返回，再从屏幕边缘滑动返回复测一次。检查主页面顶部没有多余的「返回」，首页和配置页的「＋」都能打开添加配置，首页的运行记录可以打开。连续断开和连接两次，检查状态不会短暂跳回上一个值，标题栏和底栏不闪动。模拟器的内核自检无法覆盖真机的 VPN 系统通知。

## 设置开关

在未连接 VPN 的专用 Android 13 以上模拟器上运行。使用默认字体、竖屏和足以同时容纳三个开关的窗口。点按、拖动、反向连点和重启都会校验实际设置值，并记录中英文字符混排和从右到左布局下的开关截图。脚本会在简体中文和阿拉伯语间切换，并在完成后恢复应用语言。

```sh
export FLOW_QA_OUT="$(mktemp -d)"
python3 qa/switches-android.py
```

在已断开连接、语言为「跟随系统」的 iPhone 模拟器上，运行 `testSettingsSwitches`。用例检查开关是否作为单独的系统开关向辅助功能报告状态，核对点按行文本、点按轨道、双向拖动、页面保持选中和原有值恢复。两个平台都可分别在浅色和深色下运行。在 iOS 27 上，按住并拖动 IPv6 开关，观察原生滑块的液态玻璃效果，检查松手后开关位置与设置值一致。

## 切换语言后检查页面

先在开发机启动 `bash qa/serve.sh`。`/sub-labels` 仅包含本机回环测试节点和故意使用中文的示例分组。要复现切换语言时的日志和已选项，请使用空白的专用模拟器，不要导入个人订阅。

```sh
export FLOW_QA_OUT="$(mktemp -d)"
python3 qa/labels-android.py --seed
python3 qa/labels-android.py --pages
```

`--seed` 先在简体中文界面导入本机样例，选择第二个节点，然后在应用内切到阿拉伯语。它检查设置、首页、事件、代理、规则、配置和订阅导入，再切回原语言核对节点选择。`--pages` 在这份数据上逐一核验 45 种语言的首页、代理、配置、导入和设置，检查可见标题、文字方向和可能的汉字残留。可加 `--pages ar fa he ur` 只检查这四种语言。语言选择器、外部系统面板和任意用户数据不在无汉字断言范围内。中文和日语允许汉字。

iOS 在专用模拟器上用 Xcode 依次运行 `testArabicLiveLabels`、`testAllLanguagePages`。界面语言初始为「跟随系统」。第一项切换语言并检查原有日志和选择，第二项核验 45 种语言的四个根页面和订阅导入页。单独运行第二项也可从空白测试应用开始。

## 首页英文状态回归

构建 110 在 Android 16 的 360 dp 宽度下会把 Disconnected 的最后一个字母挤到第二行。使用专用模拟器，设置默认字体大小，竖屏宽度设为 320 至 360 dp。例如分辨率为 864 × 1920、密度为 384 dpi 时，宽度为 360 dp。打开已断开连接的首页，确保没有弹窗。

```sh
export FLOW_QA_OUT="$(mktemp -d)"
# ANDROID_SERIAL 和 AVD_NAME 分别指向该模拟器的序列号与名称。
python3 qa/connection-title-android.py --avd "$AVD_NAME"
```

脚本核对模拟器名称，切换到英文，检查完整状态的高度和电源键间距，结束时恢复原语言。它不会修改显示参数或连接 VPN。另可运行 `:app:testDebugUnitTest`，其中 `ConnectionTitleTest` 检查字号上下限和测量次数。

## 界面语言与按压效果

`python3 qa/verify-languages.py` 会比较两端声明的语言、词条、占位符、原生错误映射和本地网络权限提示。可在命令后传入 APK、IPA 和模拟器 ZIP 的路径，逐个核对包内文案。它检查结构和一致性，不能判断所有译文是否自然。

在已安装本版本的专用 Android 13 以上英文模拟器中，先断开 VPN 并回到首页。以下脚本仅使用模拟器。第一项逐个切换语言，核对底部四个标签及排列方向并截图，同时检查切换前后是否保留同一个 `MainActivity` 实例。结束时恢复原语言。第二项在简体中文界面下比较按钮按下前和按住时的像素，会在本地导入一份直连示例并切回系统语言。

```sh
export FLOW_QA_OUT="$(mktemp -d)"
python3 qa/android-languages.py
adb shell am force-stop app.vergeflow.mobile
adb shell cmd locale set-app-locales app.vergeflow.mobile --locales zh-Hans
python3 qa/press-android.py
```

在 Xcode 的 `FlowUITests` 中可单独运行 `testAllLanguages`，在跟随系统状态下逐个以 45 种语言启动，检查导航文案、顺序及 RTL 镜像，并保留截图。`testTouchAppearance` 使用简体中文依次按住控件，供检查按住期间是否发生变色。测试进程会在模拟器的临时目录写入控件区域和采样时间，测试结束删除。

可用 `python3 -m pip install Pillow` 在虚拟环境中准备像素检查依赖。指定只含测试数据的 iPhone 模拟器，语言设置为跟随系统，主题保持跟随系统。下列命令各运行一次界面测试，保存按下前、按住中段与后段的截图并逐像素比较整个控件区域。屏幕分辨率和方向需保持不变。若截图耗时过长，脚本将报告采样超时。

```sh
export FLOW_SIMULATOR_ID="替换为测试模拟器的 UDID"
xcrun simctl bootstatus "$FLOW_SIMULATOR_ID" -b
xcrun simctl ui "$FLOW_SIMULATOR_ID" appearance light
python3 qa/press-ios.py
xcrun simctl ui "$FLOW_SIMULATOR_ID" appearance dark
python3 qa/press-ios.py
xcrun simctl ui "$FLOW_SIMULATOR_ID" appearance light
```


## 订阅二维码回归

以下操作仅用于没有个人资料的专用模拟器。用独立目录保存样图和日志，在一个终端从源码根目录运行回环服务。已运行的服务可直接复用，传入该次运行的日志路径即可。

    export FLOW_QA_OUT="$(mktemp -d)"
    echo "$FLOW_QA_OUT"
    swift qa/qr-fixture.swift "$FLOW_QA_OUT"
    bash qa/serve.sh 2>&1 | tee "$FLOW_QA_OUT/server.log"

在另一终端使用上一步输出的绝对路径作为 FLOW_QA_OUT。给 Android 16 ARM64 英文测试模拟器设置 1080 × 2400、420 dpi，启动时传入 -camera-back "imagefile:$FLOW_QA_OUT/camera.png"。将 ANDROID_SERIAL 指向该模拟器，安装 APK 并把应用语言设为简体中文。可在 android-smoke.sh 完成后继续执行。以下命令只在测试模拟器上切换相机权限。

    adb shell pm grant app.vergeflow.mobile android.permission.CAMERA
    python3 qa/qr-android.py camera "$FLOW_QA_OUT/server.log"
    adb shell pm revoke app.vergeflow.mobile android.permission.CAMERA
    adb shell pm set-permission-flags app.vergeflow.mobile android.permission.CAMERA user-fixed
    python3 qa/qr-android.py invalid "$FLOW_QA_OUT/server.log" --images "$FLOW_QA_OUT"
    python3 qa/qr-android.py album "$FLOW_QA_OUT/server.log" --images "$FLOW_QA_OUT"

脚本检查明文与掩码、重新扫描、确认前无请求、确认后恰好一次请求，以及相机不可用时的相册选择、拒绝无效码、保存和调用分享面板。测试不会选择分享对象。导出的 android-qr.png 可用于 iOS 交叉验证。系统选择器按时间顺序展示样图，换系统镜像后需确认首张确实为本次样图。

在独立 iPhone 模拟器上启动应用并用 simctl privacy 为测试应用授予 photos-add。按顺序运行 FlowUITests 的 testQRSave 和 testSubscriptionQR。后者依赖前一个测试保存的本地订阅码作为最新照片。再单独使用 simctl addmedia 导入 android-qr.png，运行 testQRAndroidImage 核对完整地址并返回。测试只确认 iOS 回环地址。模拟器没有真实摄像头。

HarmonyOS 先按[鸿蒙测试说明](../harmony/README.md#复现测试)启动回环服务并设置端口映射。使用 harmony.png 测试相册导入、再次扫描及保存，拒绝相机权限后重新检查相册入口。使用支持直接加载 TypeScript 的 Node.js 26、JDK 及 Android 编译依赖中的 ZXing core 3.5.4 进行独立解码验证。

    ZXING_CORE=/path/to/core-3.5.4.jar bash harmony/qa/qr/check.sh

三端真机验收请另用自己的测试账号。检查对焦、前后台切换、手电筒、取消授权和相册权限，确认系统分享选择器可取消，避免把含真实令牌的图片留在公共相册。

## 本地 VLESS 二维码回归

测试数据只含保留地址、虚构 UUID 和公开的测试向量。请只在空白测试机操作，不要把个人资料、链接或截图写到测试目录。用 `swift qa/qr-fixture.swift "$FLOW_QA_OUT"` 创建 `node.png` 和 `node-camera.png`。后者用于模拟镜头，前者用于相册。测试直接复用 `native/node_share_test.go` 中的样例，覆盖混合类型、IPv6、TLS、REALITY、Vision 和带特殊字符的节点名。

Android 16 ARM64 模拟器使用英文系统、简体中文应用、默认字体和竖屏。启动时传入 `-camera-back "imagefile:$FLOW_QA_OUT/node-camera.png"`。将 `ANDROID_SERIAL` 指向专用模拟器，将 `AVD_NAME` 设为同一模拟器的名称。下列命令调整测试应用的相机权限，创建几份本地测试配置，并写入合成的测试剪贴板及相册。脚本不会连接测试节点或选择分享对象。

    adb shell pm clear-permission-flags app.vergeflow.mobile android.permission.CAMERA user-set user-fixed
    adb shell pm grant app.vergeflow.mobile android.permission.CAMERA
    python3 qa/node-qr-android.py camera --avd "$AVD_NAME"
    python3 qa/node-qr-android.py mixed --avd "$AVD_NAME"
    adb shell pm revoke app.vergeflow.mobile android.permission.CAMERA
    adb shell pm set-permission-flags app.vergeflow.mobile android.permission.CAMERA user-set user-fixed
    python3 qa/node-qr-android.py album --avd "$AVD_NAME" --images "$FLOW_QA_OUT"

脚本检查脱敏、显示与隐藏、重新扫描、确认、原地出码、选择和返回，并将合成结果保存在 `FLOW_QA_OUT/android-node-*.png`。另用独立二维码阅读器核对其中的 URI，包括 8 位短 ID 的前导零。导出的内容只能包括当前节点，不得带出规则、DNS 或同配置中的其他节点。普通订阅继续按上一节测试，确认前不应请求回环服务。

iOS 在空白模拟器中安装应用，预先授予添加照片权限。将 Android 导出的 android-node-camera.png 作为最新照片传入同一台测试机，再单独运行 FlowUITests.testVLESSAlbumAndShare。使用 FlowUITests.testVLESSChoice 检查多节点切换与返回。鸿蒙端用 harmony/qa/test-native.sh 验证桥接返回的名称和地址，用 harmony/qa/qr/check.sh 在独立解码器中验证二维码矩阵，再在相册中选择 Android 导出的同一张测试图。
