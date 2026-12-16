# Verge Flow

[简体中文](README.md) · **English**

Native clients for Android, iOS and HarmonyOS · 45 interface languages · 1.0.0-beta.11 · Build 111 · GPL-3.0-only

[Download the Android APK](https://github.com/jacksonwu2009/verge-flow/releases/download/v1.0.0-beta.11/VergeFlow-Android-arm64.apk) · [Release notes and SHA-256](https://github.com/jacksonwu2009/verge-flow/releases/tag/v1.0.0-beta.11) · [Getting started](#getting-started)

The signed APK runs on ARM64 devices with Android 10 or later. The iOS and HarmonyOS clients are available as source code.

Verge Flow is an independent, unofficial client for phones and tablets. It uses the Mihomo core and the Rust subscription parser from a pinned revision of Clash Verge Rev. The interface, app identifiers and artwork are specific to Verge Flow. Bring your own profile or subscription. The project provides no proxy service or accounts.

## Source and builds

| Platform | Source | Build guide |
|---|---|---|
| Android | [Kotlin, Jetpack Compose and VpnService](app/src/main) | [Build for Android](#build-for-android) |
| iOS / iPadOS | [SwiftUI, Network Extension and Packet Tunnel](apple) | [Build for iPhone or iPad](#build-for-iphone-or-ipad) |
| HarmonyOS | [ArkTS, ArkUI and VpnExtensionAbility](harmony/entry/src/main) | [Build for HarmonyOS](harmony/README.en.md#command-line-build) |

All three clients share the [Go core and bridge](native), [Rust subscription parser](verge), [translations](locales/strings) and offline rule databases. Clone the entire repository. The first build generates native libraries locally. Keep signing keys and private profiles outside the checkout. See the [test guide](qa/README.en.md) and [third-party notices](NOTICE.md).

## Home screen status

Build 111 sizes the status text to fit the space beside the power button. The English word **Disconnected** stays on one line when possible. Shorter labels keep their original size. Long translations, narrow screens and large accessibility fonts can still wrap once the text reaches its minimum size. The same behavior applies while connecting, connected and disconnecting.

## Profiles screen

Since build 108, **Add subscription**, **Scan QR code** and **Import file** use consistent icon backgrounds, text styles, card layouts and tap targets in light and dark modes.

On iOS, the system photo picker passes the selected image to the app for on-device recognition. You only need to select a single image. Full photo library access is unnecessary.

## Share and import a local VLESS node

Open **Profiles** and tap **Share node** on a local profile. With a single supported node, the QR code appears immediately. With several, choose one and use Back to change the selection. Use **Copy link** to copy the `vless://` URI, save the QR image or open the system share sheet. Remote profiles have a separate **Share subscription** action.

On the receiving device, open **Profiles → Scan QR code** and scan one node with the camera or select a photo. The confirmation screen masks the user ID by default. Verify the name, host and port before importing. The app saves the node locally without contacting a subscription server. Share the original subscription if you need automatic updates.

- Export happens on the device. Only the selected node’s name and connection parameters are included. Rules, DNS settings, groups, other nodes and the source YAML stay on the sending device. The receiving profile controls routing.
- Common UUID-based TCP, WebSocket and basic gRPC configurations are supported, including compatible TLS, REALITY and Vision settings. Nodes that depend on private certificates, disabled certificate validation or a separate upstream proxy are filtered out. **Share node** appears only when a profile contains an eligible node. Copy the link for very long URIs.
- **Both the link and the QR image contain usable credentials.** Share them only with people you trust. Consider clipboard history, photo synchronization and forwarding. The node name is visible in the app and the link. Keep codes and screenshots out of public posts.

## Share and scan a subscription

1. In **Profiles**, tap **Share subscription** on a remote profile. Scan the screen from a second phone, choose **Save image** or tap **Share QR code**. This action only appears on profiles that have a subscription URL.
2. On the receiving device, open **Profiles → Scan QR code**. Point the camera at the code or tap **Photos** and choose an image with one subscription code. Photos work even when camera access is denied.
3. Review the host and port. Tap the eye to inspect the full URL, enter an optional name, then tap **Confirm and add** to download and validate the profile. **Scan again** discards the current result.

The QR code contains the entire HTTP or HTTPS subscription URL. Anyone who has the image may be able to use its token. Prefer HTTPS, share privately and check photo sync settings. VPN state, local preferences and separately saved account information stay on the device. For URLs that exceed QR capacity, use the regular import flow.

The scanner also recognizes Clash, Clash Verge and Verge Flow import links with a `url` parameter. Scanning does not open a browser or execute commands. A single VLESS node has its own local confirmation flow. Payment codes and raw profile files are rejected as subscription URLs. Verify the source of a code before using it.

## Native HarmonyOS client

Open the `harmony` directory separately in DevEco Studio. See the [HarmonyOS guide](harmony/README.en.md) for building, signing, system VPN permissions and testing. The following upgrade instructions cover Android and iOS.

## Upgrading from builds 101–110

Since build 106, you can switch profiles while connected. Tap another card to validate the profile, disconnect the old tunnel and reconnect with the new one. While disconnected, tapping a card only changes the selection. Tapping the current profile again leaves the connection alone.

Switching interrupts active connections, which can affect calls and downloads. Check the Home screen and system VPN indicator for the current state. Progress stays in the target card and the list keeps its scroll position. If validation fails, the existing connection stays active. On Android, a failed tunnel start triggers an attempt to restore the previous profile if its original revision is still available. Manually disconnecting or revoking permission cancels the switch.

On Android, disconnect the VPN before installing an update with the same application ID and a compatible signing key. Keep the existing app and its data in place. Save a separate copy of important original profiles.

| Android package | Use case |
|---|---|
| `VergeFlow-Android-arm64.apk` | The standard release download. The system extracts the native library at installation, so installed size may be larger. |
| `VergeFlow-Android-DirectLoad-arm64.apk` | Optional build for a smaller installed footprint. The system loads the native library directly from the aligned APK. The download is larger. |

Both builds use the same features, rules and languages. On iOS, the app and extension link to a single embedded `FlowEngine.framework`. Both platforms verify offline rules on first deployment. App buttons, cards, segmented controls and navigation tabs omit the gray press overlay. Selection and disabled states remain visible. The operating system draws its own permission dialogs, file pickers and secure paste controls.

## Navigation and appearance

Swipe between **Home**, **Proxies**, **Profiles** and **Settings**. Drag along the bottom bar to highlight a label and release to jump to it, or tap a tab directly. The bar has no separate selection background. Navigation stops at the first and last page. Vertical scrolling and gestures inside dialogs stay within their current views. Right-to-left languages reverse both tab order and swipe direction.

On iOS 26 and later, [SwiftUI Liquid Glass](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views) appears on the floating tab bar, top actions, power button and floating notices. iOS 17 and 18 use system materials and a solid power button. Reduce Transparency gives these controls opaque backgrounds. Reduce Motion makes the connection card change color immediately.

Tap a setting’s label or switch, or drag its thumb. On iOS 26 and later, Settings uses native switches. Touch and hold or drag the thumb to see Liquid Glass. The switches respect system accessibility settings. Android and iOS 17 and 18 keep the thumb diameter at 26 inside a 52 × 32 track with a 3-unit inset, measured in dp on Android and points on iOS. Gestures starting outside the switch still scroll or change pages.

## Language

The app follows the system by default. Open **Settings → System → Language** and search by native name, translated name, English name or language code. Changes apply immediately and persist. **System language** uses the first supported system preference and falls back to English. Simplified and Traditional Chinese have separate translations. Arabic, Persian, Hebrew and Urdu use right-to-left layouts. Android 13 and later synchronize with per-app language settings. On iOS, an explicit in-app choice takes priority.

The three clients share a [language list](locales/strings/languages.json) and `locales/strings/<language-code>.json` files with 374 common messages per language. Changing the language works offline and leaves stored profiles, provider data, names and rules unchanged. The operating system translates its own prompts. Native speakers have not reviewed every translation.

Existing event entries, sample labels and generated group names follow the selected language. [Display aliases](locales/strings/display.json) make common group and region names searchable in translation. The originals remain available for search, selection and rule matching. Bidirectional layouts preserve numbering and Latin identifiers. User-defined names, rules and raw profile text may contain other languages. Each language appears under its native name in the selector.

## Getting started

1. In **Profiles**, choose **Add subscription** or **Import file**. Use a trusted Clash YAML subscription, a local file, or paste YAML, node links or a compatible Base64 list under **Text**. Files and subscriptions have an 8 MiB limit. Use file import for long text.
2. The first profile is selected automatically. Tap another card to switch. In **Proxies**, choose a manual group and node, and optionally measure latency. Remote node providers load when the core starts.
3. On **Home**, choose **Rule**, **Global** or **Direct**, tap the power button and approve the system VPN prompt. Rule mode evaluates rules in order. Global uses the global proxy group. Direct sends traffic through the local network. Existing connections normally retain their routes after a node or mode change. Enable **Close old connections** in Settings to change this behavior. Switching profiles always rebuilds the tunnel.
4. Open **Live traffic** to inspect and close connections. Search **Routing rules** by keyword. Profile cards let you refresh, edit, add priority rules or delete a profile. A failed update keeps the last valid version. Reconnect to apply profile updates made while connected.
5. Without a subscription, choose **Add profile → Text → Insert direct example** to test import and startup. All traffic goes directly to its destination. On the iOS simulator, the power button runs a core self-test. A system VPN requires a signed build on a device.

### Check a subscription

- Under **Profiles → Add subscription**, choose **Insert test URL**. Tapping **Import profile** fetches a public example from `httpbingo.org` with zero nodes and one direct rule. Refresh the card to test updates, then delete it.
- Check the host and character count before importing a personal URL. Android accepts system shares, web links from the clipboard and multiple candidate URLs. The masked screen allows screenshots. Revealing the URL enables screen capture protection. Keep complete URLs and codes private.
- HTTP 401 and 403 indicate rejected requests. If a service reports a token error, update that subscription alone on the same network. The app identifies cached errors when detectable. An old node may continue to work after a background refresh fails.
- To migrate existing nodes, export their links from another client and paste them under **Text**. Text imports do not track provider updates.
- Leave the app’s DNS override empty to use YAML routing. An explicit `system` resolver uses the operating system for A and AAAA queries. Your network or routes must provide access to any private DNS servers.

| Feature | Android | iOS / iPadOS |
|---|---|---|
| Minimum | Android 10, arm64-v8a | 17.0, ARM64 devices and Apple silicon simulators |
| Connection | System consent, foreground service, disconnect from notification | App and Packet Tunnel extension signed by the same team with a shared App Group |
| Automation | Optional reconnect after unlock on boot, system always-on VPN settings | Optional on-demand connection, paused by manual disconnect |
| Per-app routing | Include or exclude packages visible to the system | Device-wide tunnel |
| Refresh | Manual and JobScheduler | Manual, foreground checks and BGAppRefreshTask |
| Shared features | Usage and expiry, latency sorting, live connections, rules, DNS, IPv6 and themes | Same features, with simulator coverage limited to the UI and core |

Refresh timing depends on the OS, network and power conditions. Usage and expiration appear only when the provider supplies them.

## Build for iPhone or iPad

Use an Apple silicon Mac with Xcode and the iOS 26 SDK or later, Go and Rust. Build the ARM64 libraries with the commands below before opening [VergeFlow.xcodeproj](apple/VergeFlow.xcodeproj). Select the shared `VergeFlow` scheme. For simulator-only development, build the `iphonesimulator` libraries.

**Device installation requires valid signing and the VPN entitlements.** Xcode automatic signing is recommended.

1. Sign in to an eligible Apple Developer team. Set `FLOW_BUNDLE_ID` in [apple/Config.xcconfig](apple/Config.xcconfig) to a unique identifier owned by your team. For example, `com.example.myflow` produces the main app ID, `com.example.myflow.Tunnel` and `group.com.example.myflow`. Keep credentials and signing keys out of the project.
2. In **Signing & Capabilities**, select the same team for `VergeFlow` and `FlowTunnel`. Enable the Packet Tunnel capability under Network Extensions and choose the same App Group on both targets. Register both IDs and associate them with that group. The entitlements use a shared variable and the main app declares Background fetch. Select the same team for `FlowUITests` if Xcode requests it.
3. Trust the connected iPhone or iPad, enable Developer Mode if prompted, select the device and run `VergeFlow`. Allow the VPN configuration on first connect. Signing must cover the app, its embedded framework and the extension.
4. Use a controlled profile to test DNS, requests and the system VPN indicator. Check screen lock, Wi-Fi and cellular changes, permission revocation, on-demand connections, memory pressure and restoration of the original route after disconnect.

Apple references include [Packet Tunnel Provider](https://developer.apple.com/documentation/networkextension/nepackettunnelprovider), [App Groups](https://developer.apple.com/documentation/xcode/configuring-app-groups) and [supported iOS capabilities](https://developer.apple.com/help/account/reference/supported-capabilities-ios/).

### Command-line build for Apple platforms

The reference setup uses Xcode 27.2, Go 1.27.4 and Rust 1.96.0 with a minimum deployment target of iOS 17.0. Install the appropriate simulator runtime. Run these commands from the repository root.

```sh
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
bash apple/build-core.sh
bash apple/build-release.sh
```

Both scripts accept `iphoneos` or `iphonesimulator` as a single target. Rerun `build-core.sh` after changing Go, C or Rust. Look under `build/apple/Build/Products` in `Release-iphoneos` and `Release-iphonesimulator`. After building for the simulator, run `bash apple/Launch-Simulator.command` to create or reuse a dedicated simulator and launch the app.

## Build for Android

The reference setup uses macOS ARM64, JDK 25, Android SDK Platform 37, Build Tools 36.0.0 / 37.0.0, NDK 27.1.12297006, Gradle Wrapper 9.4.1, AGP 9.2.1, Go 1.27.4, Rust 1.96.0 and Bash. The app targets API 36. The native build supports macOS and Linux SDK layouts. Set `JAVA_HOME` and `ANDROID_HOME` and put `java`, `go` and `cargo` on your PATH. Install the NDK in `$ANDROID_HOME/ndk/27.1.12297006` or set `ANDROID_NDK_HOME`. The initial sync downloads Gradle and dependencies from Google Maven and Maven Central.

```sh
rustup target add aarch64-linux-android
./gradlew :app:assembleDebug :app:testDebugUnitTest :app:lintRelease
./gradlew :app:assembleRelease
```

You can also open the repository root in Android Studio. The Gradle `preBuild` task runs [native-build.sh](native-build.sh) with vendored dependencies and the `cmfa` and `with_gvisor` tags. Rerun `bash native-build.sh` or force the task to run after editing vendored dependencies. Running `go mod vendor` over the existing directory can overwrite local patches.

- The debug APK is `app/build/outputs/apk/debug/app-debug.apk`.
- The release APK is `app/build/outputs/apk/release/app-release-unsigned.apk`. Sign it with your own key using **Generate Signed App Bundle or APK** in Android Studio or the SDK’s `apksigner`.
- Android only accepts an in-place update with a matching application ID and compatible signing key. To keep a downloaded build alongside a local test build, configure a debug `applicationIdSuffix` in `app/build.gradle`. Review deep links and package names in the tests after changing the ID.

### Build both APK variants

The default build minimizes download size. Save each unsigned APK before starting the next build.

```sh
./gradlew :app:assembleRelease
cp app/build/outputs/apk/release/app-release-unsigned.apk download-unsigned.apk
./gradlew -PflowDirectLoad=true :app:assembleRelease
cp app/build/outputs/apk/release/app-release-unsigned.apk direct-unsigned.apk
```

The packaged build uses Zopfli before signing to recompress eligible ZIP entries and verify each one. This preserves the uncompressed bytes and storage method. The following example requires Python 3.9 or later, Android SDK Build Tools and your signing key. Substitute the other input file for the direct-load build.

```sh
python3 -m venv .venv
.venv/bin/python -m pip install zopfli==0.2.3.post1
.venv/bin/python qa/compact.py download-unsigned.apk compact.apk --cache build/deflate
zipalign -P 16 -f 4 compact.apk aligned.apk
apksigner sign --ks YOUR_KEYSTORE --out signed.apk aligned.apk
apksigner verify --verbose --print-certs signed.apk
zipalign -c -P 16 4 signed.apk
```

## Core, tests and data

- `native` handles validation, routing, latency checks, statistics and IP packets. Android uses the system TUN file descriptor. iOS uses the public `packetFlow` API and bounded queues. Both use gVisor. The app runs without a local HTTP control panel.
- The Rust component in `verge` parses subscription links, filenames, usage and refresh intervals. Other apps can request imports through `clash://install-config`, `clash-verge://install-config` or `vergeflow://import`. URL-encode `url` and the optional `name`. Users must confirm the import.
- GeoIP MetaDB and GeoSite data ship with the project. Run `python3 qa/verify-rules.py` from the repository root to verify the decompressed data. Other GEO formats, ASN data and remote providers may require a network connection. When updating bundled data, review size checks, hashes and licenses across platforms.
- Inline and HTTP(S) proxy and rule providers are supported. Merge file-only providers into the profile or convert them to remote resources. The app manages cache paths. Fetches default to DIRECT unless a download proxy is specified. A missing required provider fails startup. Empty groups reject traffic by default and honor an explicit `empty-fallback`.
- The mobile clients control VPN, IPv6, DNS and routing mode. Desktop settings such as LAN listeners, proxy ports, external controllers and UIs, desktop TUN options, scripts and custom certificates are ignored. A DNS override changes the core resolver. Other apps can still use encrypted DNS. Import only trusted profiles and prefer HTTPS. Plain HTTP on iOS is subject to system networking policy.
- Android encrypts profile contents and indexes with AES-GCM protected by Android Keystore. Physical iOS devices use App Group storage with data protection available after first unlock. Both exclude these files from system backups. Provider caches can contain node information without separate per-file encryption. Events stay in memory. Latency tests send a request through each selected node, by default to `https://www.gstatic.com/generate_204`.
- The [local test guide](qa/README.en.md) covers loopback servers, a separate Android probe, iOS XCUITest and native tests. Test data stays in the source tree. See [NOTICE.md](NOTICE.md) for dependencies, patches, licenses and source hashes.
