# Local verification

[简体中文](README.md) · **English**

[Back to the project](../README.en.md)

Use dedicated test devices. These profiles end in a reject rule and can block ordinary network traffic. The services bind to `127.0.0.1` on the development machine. Loopback proxies return fixed responses without forwarding to the internet. The test APK uses `app.vergeflow.check`. Sample passwords and temporary self-signed certificates are local fixtures. Run commands from the repository root unless otherwise indicated.

## Tests without a device

Use an Apple silicon Mac with Xcode command-line tools, Go and Rust. Android tests also require the [Android build environment](../README.en.md#build-for-android).

```sh
python3 qa/verify-rules.py
python3 qa/verify-languages.py
(cd verge && cargo test --workspace --offline --locked --release)
bash qa/build-host-bridge.sh
(cd native && go test -p 4 -mod=vendor -trimpath -tags cmfa,with_gvisor -race -timeout 3m -v -count=2 .)
./gradlew :app:testDebugUnitTest :app:lintRelease
```

The host script uses Xcode’s linker to create a native-only archive under `build/cgo/macos/`. Rerun the script after changing Rust code.

Go tests use an isolated temporary directory. They feed IPv4, TCP and DNS packets into the shared packet flow, check responses and switch nodes. They also cover YAML anchors, remote providers, node lists, privacy, fallbacks and concurrent selections. Verify system consent, routes and network changes separately on a physical iOS device.

## Start the loopback services

Install Python 3, OpenSSL and Bash. In one terminal, run `bash qa/serve.sh` and wait for two READY messages. Run the other checks from a second terminal. The server script creates a temporary TLS key, certificate and `qa/sample.yaml`. Stop it with Ctrl-C to clean up the TLS files.

| Test | Android emulator | iPhone simulator |
|---|---|---|
| HTTP nodes A and B, Trojan TLS node C | `http://10.0.2.2:18080/sub` | `http://127.0.0.1:18080/sub?ios` |
| Latency endpoint | `http://10.0.2.2:18080/direct` | `http://127.0.0.1:18080/direct` |
| Dynamic nodes, rule sets, GeoIP and GeoSite | `http://10.0.2.2:18084/config` | `http://127.0.0.1:18084/config?ios` |
| Rejection and redaction | `http://10.0.2.2:18080/denied` | `http://127.0.0.1:18080/denied` |
| HTML response | `http://10.0.2.2:18080/broken` | `http://127.0.0.1:18080/broken` |
| Explicit system DNS | `http://10.0.2.2:18084/system` | `http://127.0.0.1:18084/system` |

The `/denied` endpoint should display HTTP 403 and a token rejection while hiding the server’s `NEVER-ECHO-FIXTURE` marker. The `/broken` endpoint should report an HTML page. Import `/system`, connect on Android and replace `load` with `system` in the Probe command below. Expect `system=127.0.0.1`. This check only queries localhost. Private DNS reachability depends on your network.

The proxy listeners use TCP 18081, 18082 and 18443. Simulated DNS and echo services use UDP 18085 and 18086. The reserved test destination is `192.0.2.1`. Test subscription updates by changing `qa/version.txt` on the host.

| Contents | Expected behavior |
|---|---|
| Missing or `1` | Usage shows 3.0 GB / 10.0 GB |
| `bad` | A manual update shows an error and retains the valid profile |
| `2` | A refresh shows 5.0 GB / 10.0 GB |

Restore `1` before running automated tests. These values and loopback latency are synthetic.

## Android

Use a clean Android 16 ARM64 emulator with the system language set to English. Install the JDK and Android SDK. In a second terminal, set the identifier from `adb devices`.

```sh
export ANDROID_SERIAL=emulator-5554
bash qa/android-smoke.sh /path/to/VergeFlow-Android-arm64.apk
```

The script connects only to the selected emulator, installs the app and its separate probe, tests VPN denial and approval, grants notification access and verifies provider loading and routing. It checks HTTP, UDP, DNS, local port 7890, dynamic node changes, disconnect and direct access afterward. Existing apps are left installed. If system prompt wording or permission state differs, adjust `android.py` for the image. Screenshots appear under a separate `build-qa.*` directory. Override `ANDROID_JAR` and `ANDROID_BUILD_TOOLS` for custom SDK layouts.

The script imports a second test subscription, verifies that switching offline leaves the service stopped, reconnects and checks for responses from A, B and A. Profile cards should keep their vertical positions. `ProfileSwitchTest` covers switch failure, recovery failure, waiting for confirmation and manual stop.

For manual testing, import the first static subscription above, use the local latency URL, select a node and run the probe.

```sh
adb shell am start -n app.vergeflow.check/.Probe --es op load --ei nonce 401
adb logcat -d -s FlowProbe:I
```

The latest log line should include `vpn=true`, the node letter and `/load`. Change the operation to `hold` for a request that lasts about 10 seconds. Close that connection under **Live traffic** and check that another `load` succeeds. For per-app behavior, first exclude Flow QA, then include only Flow QA. Reconnect after each change. Expect `vpn=false` and `vpn=true` respectively for `direct`. Keep the emulator dedicated to these tests.

### Android keyboard and search

Use a portrait Android 16 test emulator in Simplified Chinese with a docked software keyboard. Start the loopback server above, import and select `http://10.0.2.2:18080/sub-keyboard`, and set `ANDROID_SERIAL` and a temporary directory for `FLOW_QA_OUT`. From the home screen run `python3 qa/input-android.py`. It checks the list edge against the keyboard when opening, filtering and clearing search, then verifies the name field and import action. Repeat with a larger font on a shorter screen.

### Cancelling an Android editor

The input test also types a disposable value under **Text → Profile content** and closes the editor with the keyboard open. The profile name should remain in the import form. Reopening the editor should show an empty field. Back should dismiss only the current dialog.

Record the screen with system animations enabled. Dismiss the import form with the close button, a tap outside, and Back. Check frame by frame that the panel and dimming disappear together and the list stays in place. The protected editor may appear black in the recording. Closing it should reveal the masked form directly. Use only synthetic data for recordings.

### Android subscription refresh

1. Add a local profile and import the static subscription from the table on a dedicated emulator. Select the subscription, connect the VPN and open Profiles. Note both card positions.
2. Set `qa/version.txt` to `bad` and tap the toolbar refresh button. Verify that the saved profile, usage, selection and connection survive. Tap the failure badge to see the reason. With one subscription the app should show the error directly. A successful latency test against the local endpoint must leave the subscription error intact.
3. Set the file to `2` and refresh from the card. Usage should change to 5.0 GB and the badge should disappear, including after relaunch. Repeat with the two refresh buttons in reverse order. Restore `1` afterwards.
4. Compare the recording before, during and after each request. Slow requests should show progress inside the tapped button without inserting a row below the header. Both cards should stay in place when the number of content lines stays the same.

## HarmonyOS

Install the main app on a dedicated emulator. Start the loopback service above. Set `DEVICE` to its ID from `hdc list targets` and run `hdc -t "$DEVICE" rport tcp:18080 tcp:18080`. Leave the VPN disconnected.

1. Import `http://127.0.0.1:18080/sub-keyboard-harmony` and search for `0` in Proxies. The list should reach the software keyboard. Dismiss it and check that the tabs return and the query stays intact. In the profile forms, check that the caret and action remain visible while editing the URL, text, name and priority rules.
2. Import `http://127.0.0.1:18080/sub-retry/harmony-1`. Refresh that card and relaunch. Check that you can still view HTTP 503. Retry and check that usage changes from 3 GB to 5 GB and the failure badge clears. Refresh all twice. Expect 1/2 and then 2/2 successes, with the cards in the same positions. Choose a new suffix for each test run.
3. Remove the test mapping with `hdc -t "$DEVICE" fport rm tcp:18080 tcp:18080`.

### Cancelling a HarmonyOS editor

1. Import enough direct-only examples to fill more than one screen. Scroll to the bottom and note the last card's position. Open the add form, the card editor and priority rules in turn. Cancel each with the top back arrow and repeat with system Back.
2. Open the add form again, focus the name and tap the back arrow with the keyboard open. Check the recording frame by frame. The cards should appear in their original positions as soon as the list returns and stay there as the keyboard closes.
3. Using only sample data, record closing the local profile editor. The protected black frames should transition directly to the list without revealing the editor contents. Finally, import another example from the toolbar and verify that the new card is visible at the top.

## iOS

Run `FlowUITests/testRefreshRecovery` on a fresh simulator with the loopback server. Each `/sub-retry/` address returns a valid profile, HTTP 503, updated content, an invalid document and a recovered profile in sequence. This covers error persistence across launches, individual retries, bulk retries and partial success.

With the software keyboard on, run `FlowUITests/testSubscriptionKeyboard` to check masking, editing after reveal and the import button position. The test cancels with the keyboard open, checks that the keyboard and sheet close, verifies that Profiles stays selected and the toolbar add button works, then reopens the sheet to check for discarded input. With a sample profile, record both tapping Cancel and swiping down. Check for smooth dimming and stable card positions frame by frame.

Create a clean iPhone simulator in Xcode. Find its UDID with `xcrun simctl list devices available`. Make sure it has no profiles, build the [simulator libraries](../README.en.md#command-line-build-for-apple-platforms) and start the loopback services.

```sh
export FLOW_SIMULATOR_ID="YOUR_SIMULATOR_UDID"
bash qa/ios-smoke.sh
```

The script runs six sequential XCUITest groups against one simulator. They share profiles and cover node selection, restart and refresh, latency, malformed subscriptions, offline examples, remote node and rule providers, error redaction and language persistence. Each group writes a separate `.xcresult` and log. Open the result in Xcode to view screenshots. Override `FLOW_DERIVED_DATA` and `FLOW_TEST_RESULTS` with absolute paths. For a complete rerun, use a fresh simulator to avoid duplicate profiles.

Run `FlowUITests/testProfileSwitch` separately on a second clean simulator using the same services. Use Xcode’s test navigator or select only that test in the `xcodebuild` command in `ios-smoke.sh`. Check selection, repeated taps, card positions and persistence after restart.

Test VPN disconnect and reconnect on a signed physical device against a server you control and can reach from the device. The addresses in the table are specific to the local simulators.

## Navigation and system settings

Use a dedicated Android 13 or later emulator in portrait, with the app installed and VPN disconnected. Set `ANDROID_SERIAL` and use the default font size. A 1080 × 2400 display works for these checks. The script tests page swipes, edge behavior, dragging the bottom bar, tapping tabs, vertical scrolling, the System section and Back in Simplified Chinese and Arabic. It also checks that the language detail screen keeps horizontal gestures local. The original app language is restored.

```sh
export FLOW_QA_OUT="$(mktemp -d)"
python3 qa/tabs-android.py
```

For iOS, use a dedicated simulator with **System language** selected. Run these `FlowUITests` cases in Xcode. They require no external subscription.

| Test | Coverage |
|---|---|
| `testTabNavigation` | Consecutive pages, boundaries, scrolling, dragging across the tab bar, taps and single selection |
| `testRightToLeftTabs` | Arabic order, swipe direction, target selection and a Settings screenshot |
| `testNavigationAndSheets` | Language detail, edge navigation and horizontal gestures in the add-profile sheet |
| `testLanguageBackKeepsHeadersInteractive` | Back out of Language twice without making a selection. Check the Settings, Home and Profiles header actions and switch tabs directly from a detail screen. |
| `testLanguageKeepsSettingsPosition` | Scroll Settings on an iPhone, switch to Traditional Chinese and restore the system language. Verify the Language row position, localized label, selected tab and header action. |
| `testBottomClearance` | The About row stays fully visible and tappable at the bottom of Settings |

On an iPhone 13 running iOS 18, connect a signed build using a test VPN profile. Open Settings → Language and go back without choosing a language. Repeat with an edge swipe. Check that no extra Back title appears on any tab, both Home and Profiles open the editor from the top + button, and Home opens Events. Disconnect and reconnect twice. Check for any brief return to the previous state or flicker in the header or tab bar. The simulator core check cannot exercise system VPN notifications on a device.

## Settings switches

Use a disconnected Android 13 or later emulator with default font size and room for three switches in portrait. The script verifies stored state after taps, drags, rapid reversals and relaunch. It captures mixed-script and right-to-left layouts in Simplified Chinese and Arabic, then restores the original language.

```sh
export FLOW_QA_OUT="$(mktemp -d)"
python3 qa/switches-android.py
```

On a disconnected iPhone simulator following the system language, run `testSettingsSwitches`. It checks accessible switch state, label taps, track taps, drags in both directions, tab selection and restoration of the original values. Repeat in light and dark mode on both platforms. On iOS 27, press and drag the IPv6 thumb to inspect the native Liquid Glass effect. Check that the final position matches the setting after release.

## Screens after a language change

Start `bash qa/serve.sh` on the host. The `/sub-labels` fixture uses loopback nodes and intentionally includes Chinese group names. Use a blank test emulator without personal subscriptions to reproduce the initial event history and selection.

```sh
export FLOW_QA_OUT="$(mktemp -d)"
python3 qa/labels-android.py --seed
python3 qa/labels-android.py --pages
```

`--seed` imports the local example in Simplified Chinese, selects the second node, switches to Arabic and checks Settings, Home, Events, Proxies, Rules, Profiles and subscription import. It switches back and checks the selected node. `--pages` uses this data to inspect Home, Proxies, Profiles, import and Settings in 45 languages. It checks visible labels, text direction and unexpected Chinese characters. Select a subset with `--pages ar fa he ur`. The language picker, external panels and arbitrary user content are excluded from the character assertion. Chinese and Japanese allow Han characters.

On iOS, start with **System language** and run `testArabicLiveLabels`, then `testAllLanguagePages`. The former checks existing events and selections after switching. The latter checks the four main pages and subscription import in every language. It can also run alone on an empty installation.

## English status label

In build 110 the final letter of **Disconnected** wrapped on Android 16 at 360 dp. Use a dedicated portrait emulator at 320–360 dp with the default font scale. An 864 × 1920 display at 384 dpi is 360 dp wide. Start on the disconnected Home screen without a dialog.

```sh
export FLOW_QA_OUT="$(mktemp -d)"
# Set ANDROID_SERIAL and AVD_NAME for the same emulator.
python3 qa/connection-title-android.py --avd "$AVD_NAME"
```

The script checks the emulator name, selects English and measures the full label height and gap from the power button. It restores the original language without connecting or changing display parameters. `ConnectionTitleTest` under `:app:testDebugUnitTest` checks the font size bounds and measurement count.

## Localization and press feedback

`python3 qa/verify-languages.py` compares Android and iOS declarations, strings, placeholders, native errors and local-network prompts. Pass APK, IPA or simulator ZIP paths as extra arguments to compare packaged messages. A structural check cannot judge whether a translation sounds natural.

Use a dedicated English Android 13 or later emulator with the app installed and VPN disconnected. Start on Home. The first script changes languages, checks the four bottom labels and layout direction, takes screenshots and verifies that each switch keeps the same `MainActivity` instance. It restores the original locale at the end. The second compares pixels before and during a press in Simplified Chinese, imports a direct profile and restores the system language.

```sh
export FLOW_QA_OUT="$(mktemp -d)"
python3 qa/android-languages.py
adb shell am force-stop app.vergeflow.mobile
adb shell cmd locale set-app-locales app.vergeflow.mobile --locales zh-Hans
python3 qa/press-android.py
```

In Xcode, run `FlowUITests/testAllLanguages` with the app following the system. It launches in each of the 45 languages, verifies labels, order and right-to-left mirroring, and saves screenshots. `testTouchAppearance` holds individual controls in Simplified Chinese. Control regions and timing data are recorded temporarily on the simulator and removed after the test.

Install Pillow in a virtual environment with `python3 -m pip install Pillow`. Use a test iPhone simulator following the system language and theme. Each run compares pixels across the full control before a press, midway and near the end. Keep resolution and orientation fixed. The script reports a timeout when screenshots take too long.

```sh
export FLOW_SIMULATOR_ID="YOUR_SIMULATOR_UDID"
xcrun simctl bootstatus "$FLOW_SIMULATOR_ID" -b
xcrun simctl ui "$FLOW_SIMULATOR_ID" appearance light
python3 qa/press-ios.py
xcrun simctl ui "$FLOW_SIMULATOR_ID" appearance dark
python3 qa/press-ios.py
xcrun simctl ui "$FLOW_SIMULATOR_ID" appearance light
```

## Subscription QR codes

Use dedicated simulators with no personal data. Create a directory for generated images and logs. In the first terminal, start the fixture server from the repository root. An existing server’s log can also be used.

```sh
export FLOW_QA_OUT="$(mktemp -d)"
echo "$FLOW_QA_OUT"
swift qa/qr-fixture.swift "$FLOW_QA_OUT"
bash qa/serve.sh 2>&1 | tee "$FLOW_QA_OUT/server.log"
```

In the second terminal, set `FLOW_QA_OUT` to the absolute path printed above. Use an English Android 16 ARM64 emulator with a 1080 × 2400 screen at 420 dpi. Start it with `-camera-back "imagefile:$FLOW_QA_OUT/camera.png"`. Set `ANDROID_SERIAL`, install the APK and choose Simplified Chinese in the app. These checks can follow the Android smoke test. The permission changes below are only for the test emulator.

```sh
adb shell pm grant app.vergeflow.mobile android.permission.CAMERA
python3 qa/qr-android.py camera "$FLOW_QA_OUT/server.log"
adb shell pm revoke app.vergeflow.mobile android.permission.CAMERA
adb shell pm set-permission-flags app.vergeflow.mobile android.permission.CAMERA user-fixed
python3 qa/qr-android.py invalid "$FLOW_QA_OUT/server.log" --images "$FLOW_QA_OUT"
python3 qa/qr-android.py album "$FLOW_QA_OUT/server.log" --images "$FLOW_QA_OUT"
```

Check masking, reveal, rescanning, zero requests before confirmation and exactly one afterward. With the camera unavailable, check the image picker, invalid code rejection, saving and the share sheet. No recipient is selected. Use `android-qr.png` to test iOS compatibility. On a different system image, verify that the newest item in the picker is the intended fixture.

On a dedicated iPhone simulator, grant `photos-add` with `simctl privacy`. Run `testQRSave` before `testSubscriptionQR` so the latest photo is the local code. Import `android-qr.png` separately with `simctl addmedia` and run `testQRAndroidImage` to check the address and Back action. Only confirm the iOS loopback URL. The simulator has no physical camera.

For HarmonyOS, follow the [loopback and port-forwarding setup](../harmony/README.en.md#reproduce-the-tests). Test photo import, rescan and save with `harmony.png`, then repeat with camera permission denied. For independent decoding use Node.js 26 with TypeScript support, the JDK and ZXing core 3.5.4 from the Android dependencies.

```sh
ZXING_CORE=/path/to/core-3.5.4.jar bash harmony/qa/qr/check.sh
```

On physical devices, use a dedicated test account. Check focus, background and foreground transitions, flashlight, revocation, photo access and canceling system sharing. Keep images carrying real tokens out of shared albums.

## Local VLESS QR codes

Fixtures use reserved addresses, synthetic UUIDs and public test vectors. Use an empty device and keep private links and screenshots out of the test directory. Generate `node.png` for photo import and `node-camera.png` for the simulated camera with `swift qa/qr-fixture.swift "$FLOW_QA_OUT"`. These examples reuse `native/node_share_test.go` and cover mixed profiles, IPv6, TLS, REALITY, Vision and names containing special characters.

Use an Android 16 ARM64 emulator with an English system, Simplified Chinese app language, default font and portrait layout. Start it with `-camera-back "imagefile:$FLOW_QA_OUT/node-camera.png"`. Set `ANDROID_SERIAL` and `AVD_NAME` to the same test emulator. These commands update test camera permissions, create local profiles and put synthetic data on the clipboard and in Photos. The scripts neither connect to the sample nodes nor select a recipient.

```sh
adb shell pm clear-permission-flags app.vergeflow.mobile android.permission.CAMERA user-set user-fixed
adb shell pm grant app.vergeflow.mobile android.permission.CAMERA
python3 qa/node-qr-android.py camera --avd "$AVD_NAME"
python3 qa/node-qr-android.py mixed --avd "$AVD_NAME"
adb shell pm revoke app.vergeflow.mobile android.permission.CAMERA
adb shell pm set-permission-flags app.vergeflow.mobile android.permission.CAMERA user-set user-fixed
python3 qa/node-qr-android.py album --avd "$AVD_NAME" --images "$FLOW_QA_OUT"
```

Check masking, reveal, rescan, confirmation, immediate QR generation, node selection and Back. The script saves results in `FLOW_QA_OUT/android-node-*.png`. Verify each URI with an independent reader, including the leading zeroes of the eight-digit short ID. The result must contain only the selected node. Check that rules, DNS and other nodes stay local. Use the preceding section for subscriptions and verify no request is sent before confirmation.

On a clean iPhone simulator, grant permission to add photos. Import `android-node-camera.png` from the Android run as the newest photo and run `FlowUITests.testVLESSAlbumAndShare` alone. Check multiple nodes and Back with `FlowUITests.testVLESSChoice`. For HarmonyOS, verify bridge names and links using `harmony/qa/test-native.sh`, check QR matrices with the independent decoder in `harmony/qa/qr/check.sh` and select the same Android image from Photos.
