# Verge Flow for HarmonyOS

[简体中文](README.md) · **English**

[Back to the project](../README.en.md)

**1.0.0-beta.11 · Build 111 · ARM64 phones and tablets · GPL-3.0-only**

This client uses ArkTS, ArkUI and the HarmonyOS Stage model. It targets HarmonyOS 7.0 (API 26) and declares HarmonyOS 5.0 (API 12) as its minimum. Tests used a 7.0.0.107 phone emulator. API levels 12 through 25, tablets and physical phones still need individual validation.

## Connection status

Build 111 fits the status label into the available width beside the power button. The font ranges from 16 to 31 fp. If the text still needs more space at the smallest size, it can wrap.

## What has been tested

- Build 110 ran as a release HAP on the HarmonyOS 7.0.0.107 ARM64 emulator. Tests covered importing VLESS images from Android and iOS, masked confirmation, rescanning, copying, saving to Photos, opening the share sheet, switching nodes in a mixed profile, Back, cold launch and subscription QR codes. Two saved images decoded to the expected Android REALITY and IPv6 links.
- Earlier emulator tests covered the direct example, subscription import and refresh, node selection, rule lists, light and dark themes, Arabic layout, settings switches and bottom-bar gestures.
- A system image used for VPN testing lacked `com.huawei.hmos.vpndialog`, so the permission request returned unauthorized. The app kept the session disconnected.
- A separate test app loaded the corresponding native library and used a socket pair as a simulated VPN interface. It completed three start/stop cycles, DNS packet tests, TCP responses on two loopback routes, latency measurements and byte counters. Physical-device authorization, the real interface, routing other apps, screen-off behavior and mobile network changes still require testing.
- The test examples run locally. Flow Lab is a profile name from the fixture server. Test routes, personal nodes and user subscriptions are excluded from production packages.
- See [NOTICE.md](../NOTICE.md) for upstream sources and licenses.

## Open in DevEco Studio

1. Clone the whole repository so `native`, `verge`, `locales` and `resources` remain siblings of `harmony`. Open the `harmony` directory containing `build-profile.json5` and wait for synchronization.
2. On the first build and after core changes, follow the [full build instructions](#command-line-build) to generate `entry/libs/arm64-v8a/libvergeflow.so` and synchronize rule and language resources.
3. The ARM64 emulator accepts unsigned HAPs. For a physical device, follow [Huawei’s signing guide](https://developer.huawei.com/consumer/cn/doc/app/agc-help-debug-overview-0000001955332054/). In **File → Project Structure → Project → Signing Configs**, configure automatic signing or a certificate and profile matching the device and package. Select the device and run `entry`.
4. The application ID is `app.vergeflow.mobile`. If you change it for signing, update `AppScope/app.json5`, `BUNDLE` in `entry/src/main/ets/core/Models.ets` and the relevant tests. The VPN extension and per-app settings use the same identifier.
5. Keep certificates, private keys, personal YAML and subscription URLs outside the repository. Debug-signed and unsigned packages are for development only.

## Using the client

1. In **Profiles**, add a trusted subscription, choose a file or paste text. The limit for subscriptions and files is 8 MiB. Supported inputs include Clash YAML, compatible node links and Base64 lists. By default, a URL preview shows the host, port and length. Prefer HTTPS. Use the system’s secure paste control. The app requests window privacy protection when showing an unmasked URL or profile text.
2. The first profile is selected automatically. Tap a card to change profiles. **Direct only** tests the local flow without a remote exit. Refresh an individual subscription with the card’s refresh button. A new version replaces the old one only after validation.
3. In **Proxies**, select a manual group and a node. Test a single node or a group against the configured URL. The UI translates some standard names and regions while preserving the provider’s node names and rules.
4. Choose **Rule**, **Global** or **Direct** on Home. The status under **VPN** is independent of the profile name or selected group. Tap the power button and grant system permission on first use. When connected, switching profiles validates the new profile before disconnecting and reconnecting. When offline, only the selection changes. Disconnect before changing DNS, IPv6 or the app list.
5. **Per-app VPN** supports all apps, selected apps only or bypassing selected apps. Enter one HarmonyOS bundle name per line. The client excludes itself and does not need a device-wide app inventory. Permissions, OS version and application visibility affect routing. Rule mode still applies profile rules.
6. Change language and appearance under **Settings → System**. HarmonyOS provides 376 messages per language in 45 languages. Arabic, Hebrew, Persian and Urdu have right-to-left layouts. System controls and provider content may use other languages. Native speakers have not reviewed every translation.
7. Automatic refresh is off by default. When enabled, it runs while the app is in the foreground and no profile is being edited. The provider interval takes precedence, with a one-hour minimum and one-day default. Connected profiles are skipped. Failed updates wait at least one hour before automatic retry. The app schedules no periodic background job.

## Share a local VLESS node

Tap **Share node** on a local profile. A single compatible node opens its code immediately. When several qualify, choose one or go back to select another. You can copy the `vless://` link, save the image or open the system share sheet.

On the receiving device choose **Profiles → Scan QR code**, then scan with the camera or select a picture. Review the name, host and port while the user ID is masked. Confirming imports a local node without contacting a subscription server. Use the original subscription for automatic updates.

- Only the selected name and connection parameters are exported. Rules, DNS, groups, other nodes and YAML stay on the sending device.
- Common UUID-based TCP, WebSocket and basic gRPC links can include TLS, REALITY and Vision settings. Nodes that rely on private certificates, disabled certificate validation or upstream proxies are omitted. If none qualify, the action is hidden. Copy long links directly.
- **The link and QR code carry credentials.** Share privately and check clipboard history and photo sync. The node name is visible in the link.

## Subscription QR codes

**Profiles → Scan QR code** uses Scan Kit. Use the flashlight when needed or tap **Photos** to choose an image, including when camera access is denied. The confirmation screen initially shows the scheme, domain and port. The app waits for **Confirm and add** before making a request.

**Share subscription** generates the QR code locally for a remote profile. Sharing uses a temporary PNG. Saving requires confirmation in a system dialog. The image contains the full subscription token, so keep it private. The app uses the system picker without requesting broad photo access. Emulator tests covered photo import, rescan, download confirmation, generation, save and share. A physical device is needed to check the live camera and flashlight.

## Project layout

| Path | Responsibility |
|---|---|
| `entry/src/main/ets/pages` and `ui` | ArkUI navigation, profile editing, proxies, charts and settings |
| `entry/src/main/ets/core` | Encrypted storage, state, localization, app selection and system routes |
| `entry/src/main/ets/tunnel/FlowTunnel.ets` | [VpnExtensionAbility](https://developer.huawei.com/consumer/cn/doc/harmonyOS-guides/net-vpnextension/), interface setup and shutdown |
| `entry/src/main/cpp/bridge.c` | Asynchronous N-API jobs, read-only request copies and descriptor lifetimes |
| `../native` | Go, Mihomo v1.19.35, gVisor packet handling, downloads and a private Unix socket |
| `../verge` | Rust parser for subscriptions, usage and filenames |
| `scripts` and `toolchain` | Resource generation, builds, OpenHarmony Go patch and notices |
| `qa` | Host tests, standalone ARM64 test app, local services and HAP verification |

Sensitive indexes and profiles use AES-256-GCM. A random key resides in the system Asset Store with key synchronization disabled. Rules and provider data may be cached in the app’s private directory. Event history omits subscription contents. The app exposes no LAN management endpoint. Keep original profiles somewhere safe before uninstalling.

## Command-line build

[Go toolchain notes](toolchain/README.md)

The reference setup uses macOS ARM64, the DevEco Studio API 26 SDK, Hvigor 6.26.8 and Python 3. For a custom installation, point `DEVECO_STUDIO_HOME` to the Contents directory of DevEco-Studio.app. Run these commands from `harmony/`.

Install Rust 1.96.0 and Go 1.27.4. Skip the first step if rustup already provides the matching `aarch64-unknown-linux-ohos` standard library. Alternatively, set `OHOS_RUST_SYSROOT` to its root containing `lib/rustlib`. Go cross-compilation requires a toolchain supporting `openharmony/arm64`. Set `OHOS_GO_HOME` to reuse an existing toolchain. The preparation scripts work in an isolated directory and verify the patch or standard library archive.

```bash
bash scripts/prepare-rust.sh
bash scripts/prepare-go.sh
bash build.sh release
python3 qa/check-hap.py
```

The output is `entry/build/default/outputs/default/entry-default-unsigned.hap`. The verifier checks the default package manifest, permissions, native library, offline rule hashes, translation placeholders and exclusion of test code. After a full build, use `VF_SKIP_NATIVE=1 bash build.sh release` to reuse the native library for interface or translation work.

A generic Linux ARM64 archive failed to start on the tested emulator. This project uses the OpenHarmony Go toolchain, the HarmonyOS NDK and Rust’s OHOS target. The build verifies thread-local storage relocations. Go and Rust dependencies are vendored with locked versions. Install the Huawei SDK and compilers separately.

## Reproduce the tests

On a phone emulator with Simplified Chinese as the system language, scroll Settings until Language is near the middle of the screen. Switch to Traditional Chinese and back. Check that the list stays in place and the heading, rows and tabs all update. Switch to Arabic and verify the mirrored layout. Select the system language and check that the original Chinese layout and scroll position return.

Run `bash qa/test-native.sh` on an Apple silicon Mac to test the Rust parser, encrypted storage, errors, packet I/O and shared core.

The separate app uses `app.vergeflow.probe`. Its disposable project lives at `../build/harmony/device-test`. Run `bash qa/build-device.sh` for offline checks of encryption, languages, routes, node selection and DNS. For TCP tests, start `python3 qa/device/fixture.py` in another terminal. It listens on loopback only. Target a dedicated emulator.

```bash
source scripts/toolchain.sh
hdc list targets
# Replace the example with the test emulator's HDC identifier.
DEVICE=127.0.0.1:14647
for p in 45831 45832 45833
do
  hdc -t "$DEVICE" rport "tcp:$p" "tcp:$p"
done
VF_QA_NETWORK=1 bash qa/build-device.sh
hdc -t "$DEVICE" install -r ../build/harmony/device-test/entry/build/default/outputs/default/entry-default-unsigned.hap
hdc -t "$DEVICE" shell aa start -a EntryAbility -b app.vergeflow.probe
```

Expect `PASS` and `192.0.2.25`, with `vf-blue` and `vf-mint` on the two TCP routes. Stop the local service and remove the test mappings.

```bash
for p in 45831 45832 45833
do
  hdc -t "$DEVICE" fport rm "tcp:$p" "tcp:$p"
done
```

On hardware, verify automatic reconnect between profiles and check the actual exit route. Cover granting and denying authorization, disconnecting from notifications, network changes, long background sessions, package lists, IPv4, IPv6, DNS and restoring the original routes. Use only test profiles you are authorized to use.
