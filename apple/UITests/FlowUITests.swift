// SPDX-License-Identifier: GPL-3.0-only
// Use a dedicated simulator. testSubscription needs qa/fixtures.py on this Mac.
import XCTest

@MainActor final class FlowUITests: XCTestCase {
    let app = XCUIApplication()
    override func setUpWithError() throws {
        continueAfterFailure = false
        // Test the framework in the signed app bundle, not a sibling copy
        // in DerivedData that a simulator process may not be able to read.
        app.launchEnvironment["DYLD_FRAMEWORK_PATH"] = ""
        app.launchEnvironment["DYLD_LIBRARY_PATH"] = ""
    }
    func capture(_ title: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.lifetime = .keepAlways; attachment.name = title
        add(attachment)
    }
    func launch() {
        app.launchArguments = ["-AppleLanguages","(zh-Hans)","-AppleLocale","zh_CN"]
        app.launch()
        XCTAssertTrue(tabButton("配置").waitForExistence(timeout:15))
    }
    private func tabButton(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH 'flow-tab-' AND label == %@",label)).firstMatch
    }
    func tab(_ name: String) {
        let button = tabButton(name)
        XCTAssertTrue(button.waitForExistence(timeout:5))
        button.tap()
    }
    func button(_ id: String, wait: TimeInterval = 8) {
        let element = app.buttons[id].firstMatch
        XCTAssertTrue(element.waitForExistence(timeout:wait), "missing button \(id)")
        element.tap()
    }
    func contains(_ text: String, wait: TimeInterval = 6) -> Bool {
        app.descendants(matching:.any).matching(NSPredicate(format:"label CONTAINS %@",text)).firstMatch.waitForExistence(timeout:wait)
    }
    // Selection is applied after the asynchronous core preview and save.
    func waitForSelection(_ label: String) -> Bool {
        let ready = XCTNSPredicateExpectation(
            predicate: NSPredicate(format:"selected == YES"), object: app.buttons[label].firstMatch)
        return XCTWaiter.wait(for:[ready],timeout:12) == .completed
    }
    // Run on an empty, dedicated simulator with the local QA server.
    func testProfileSwitch() throws {
        #if targetEnvironment(simulator)
        launch()
        func card(_ name: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "identifier == 'profile-card' AND label CONTAINS %@", name)).firstMatch
        }
        for name in ["SwitchA","SwitchB"] {
            app.open(URL(string:"clash-verge://install-config?name=\(name)&url=http%3A%2F%2F127.0.0.1%3A18080%2Fsub%3Fios%26name%3D\(name)")!)
            button("save-profile")
            XCTAssertTrue(card(name).waitForExistence(timeout:15))
        }
        let a = card("SwitchA"), b = card("SwitchB")
        XCTAssertTrue(a.isSelected)
        let first = a.frame, second = b.frame
        for target in [b,b,a,b] {
            target.tap()
            let selected = XCTNSPredicateExpectation(predicate:NSPredicate(format:"isSelected == YES"),object:target)
            XCTAssertEqual(XCTWaiter.wait(for:[selected], timeout:10), .completed)
            XCTAssertEqual(a.frame, first)
            XCTAssertEqual(b.frame, second)
            XCTAssertFalse(app.alerts.firstMatch.exists)
        }
        capture("iOS-ProfileSwitch")
        app.terminate()
        launch()
        tab("配置")
        XCTAssertTrue(b.waitForExistence(timeout:10))
        XCTAssertTrue(b.isSelected)
        #endif
    }
    // Generate a known image using the real profile and export path.
    func testQRSave() throws {
        #if targetEnvironment(simulator)
        launch()
        app.open(URL(string:"clash-verge://install-config?name=Flow%20Lab&url=http%3A%2F%2F127.0.0.1%3A18080%2Fsub-ios%3Ftoken%3Ddemo%2Bq%252Fa%253D%26check%3D44")!)
        button("save-profile")
        XCTAssertTrue(contains("Flow Lab",wait:25))
        button("qr-share")
        XCTAssertTrue(contains("用另一台设备",wait:20))
        capture("QR-Share")
        button("qr-save")
        XCTAssertTrue(contains("图片已保存",wait:25))
        capture("QR-Saved")
        button("qr-back")
        #endif
    }
    // Run on an isolated simulator with qa/serve.sh and the local QR fixture
    // as the newest photo. Photos add-only access is pre-granted by simctl.
    func testSubscriptionQR() throws {
        #if targetEnvironment(simulator)
        launch()
        tab("配置")
        button("qr_scan")
        XCTAssertTrue(contains("相机不可用",wait:8))
        capture("QR-Scan")
        button("qr_album")
        let album = app.images.matching(identifier:"PXGGridLayout-Info").firstMatch
        guard album.waitForExistence(timeout:45) else {
            capture("QR-Photo-picker")
            XCTFail("Missing fixture photo")
            return
        }
        album.tap()
        let address = app.staticTexts["qr-address"].firstMatch
        XCTAssertTrue(address.waitForExistence(timeout:65))
        XCTAssertEqual(address.label,"http://127.0.0.1:18080/••••••")
        capture("QR-Confirm")
        button("qr-reveal")
        XCTAssertEqual(address.label,"http://127.0.0.1:18080/sub-ios?token=demo+q%2Fa%3D&check=44")
        button("qr-reveal")
        button("qr-rescan")
        XCTAssertTrue(contains("相机不可用"))
        button("qr_album")
        XCTAssertTrue(album.waitForExistence(timeout:45))
        album.tap()
        XCTAssertTrue(address.waitForExistence(timeout:65))
        let name = app.textFields["qr-name"]
        name.tap()
        name.typeText("Orbit\n")
        app.staticTexts["确认添加订阅"].tap()
        button("qr-confirm")
        XCTAssertTrue(contains("Orbit",wait:18))
        capture("QR-Profiles")
        button("qr-share")
        XCTAssertTrue(contains("用另一台设备",wait:15))
        capture("QR-Share")
        button("qr-save")
        XCTAssertTrue(contains("图片已保存",wait:10))
        button("qr-send")
        let sheet = app.otherElements["ActivityListView"]
        XCTAssertTrue(sheet.waitForExistence(timeout:5) || app.sheets.firstMatch.exists || app.collectionViews.firstMatch.exists)
        capture("QR-System-share")
        #endif
    }
    // The newest photo must be the Android fixture from qa/qr-android.py.
    // Its host is Android-specific, so this test must never press confirm.
    func testQRAndroidImage() throws {
        #if targetEnvironment(simulator)
        launch()
        tab("配置")
        button("qr_scan")
        button("qr_album")
        let album = app.images.matching(identifier:"PXGGridLayout-Info").firstMatch
        XCTAssertTrue(album.waitForExistence(timeout:45))
        capture("QR-Android-picker")
        album.tap()
        let address = app.staticTexts["qr-address"].firstMatch
        XCTAssertTrue(address.waitForExistence(timeout:60))
        XCTAssertEqual(address.label,"http://10.0.2.2:18080/••••••")
        button("qr-reveal")
        XCTAssertEqual(address.label,"http://10.0.2.2:18080/sub-album?token=demo+q%2Fa%3D&check=43")
        button("qr-rescan")
        button("qr-back")
        button("qr-share")
        XCTAssertTrue(contains("用另一台设备",wait:20))
        button("qr-send")
        XCTAssertTrue(contains("拷贝",wait:12) || contains("存储图像",wait:2) || contains("隔空投送",wait:2))
        capture("QR-SystemShare")
        #endif
    }
    func testSubscription() throws {
        #if targetEnvironment(simulator)
        launch()
        app.open(URL(string:"clash-verge://install-config?name=Flow%20Lab&url=http%3A%2F%2F127.0.0.1%3A18080%2Fsub%3Fios")!)
        button("save-profile")
        XCTAssertTrue(contains("Flow Lab",wait:12))
        XCTAssertTrue(contains("3.0 GB / 10.0 GB"))
        capture("iOS-Profiles")
        tab("代理")
        button("回环 B · 薄荷 🌿")
        XCTAssertTrue(waitForSelection("回环 B · 薄荷 🌿"))
        capture("iOS-Nodes")
        tab("首页")
        XCTAssertTrue(contains("回环 B"))
        capture("iOS-Home")
        button("内核自检")
        XCTAssertTrue(contains("配置与内核自检通过",wait:12))
        capture("iOS-Check")
        button("好")
        button("全局")
        XCTAssertTrue(contains("全局代理"))
        button("规则")
        tab("设置")
        capture("iOS-Settings")
        app.terminate()
        launch()
        XCTAssertTrue(contains("回环 B"))
        tab("配置")
        button("更新 Flow Lab")
        XCTAssertTrue(contains("配置已更新",wait:12))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        tab("首页")
        XCTAssertTrue(contains("回环 B"))
        #else
        throw XCTSkip("Loopback subscription fixture requires a simulator.")
        #endif
    }
    // Run on a fresh simulator with qa/fixtures.py.
    func testRefreshRecovery() throws {
        #if targetEnvironment(simulator)
        launch()
        let address = "http%3A%2F%2F127.0.0.1%3A18080%2Fsub-retry%2Fios-" + UUID().uuidString
        app.open(URL(string:"clash-verge://install-config?name=Retry&url=" + address)!)
        button("save-profile")
        let error = app.buttons["profile-refresh-error"].firstMatch
        let refresh = app.buttons["更新 Retry"].firstMatch
        let result = app.staticTexts["refresh-result"].firstMatch
        XCTAssertTrue(refresh.waitForExistence(timeout:15))
        let before = refresh.frame
        button("更新全部订阅")
        XCTAssertTrue(error.waitForExistence(timeout:12))
        XCTAssertTrue(result.label.contains("503"))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertTrue(contains("3.0 GB / 10.0 GB"))
        XCTAssertEqual(refresh.frame.minY,before.minY,accuracy:1)
        app.terminate()
        launch()
        tab("配置")
        button("profile-refresh-error")
        XCTAssertTrue(contains("503"))
        button("好")
        refresh.tap()
        XCTAssertTrue(contains("5.0 GB / 10.0 GB",wait:12))
        XCTAssertFalse(error.exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertEqual(refresh.frame.minY,before.minY,accuracy:1)
        refresh.tap()
        XCTAssertTrue(error.waitForExistence(timeout:12))
        XCTAssertTrue(contains("5.0 GB / 10.0 GB"))
        button("更新全部订阅")
        XCTAssertTrue(contains("配置已更新",wait:12))
        XCTAssertFalse(error.exists)
        XCTAssertEqual(refresh.frame.minY,before.minY,accuracy:1)

        let other = "http%3A%2F%2F127.0.0.1%3A18080%2Fsub-retry%2Fios-" + UUID().uuidString
        app.open(URL(string:"clash-verge://install-config?name=Mixed&url=" + other)!)
        button("save-profile")
        XCTAssertTrue(app.buttons["更新 Mixed"].waitForExistence(timeout:12))
        button("更新全部订阅")
        XCTAssertTrue(contains("已更新 1 / 2 个订阅",wait:12))
        XCTAssertTrue(error.exists)
        button("更新全部订阅")
        XCTAssertTrue(contains("已更新 2 / 2 个订阅",wait:12))
        XCTAssertFalse(error.exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        #else
        throw XCTSkip("Loopback subscription fixture requires a simulator.")
        #endif
    }

    // The simulator needs its software keyboard enabled. No URL is submitted.
    func testSubscriptionKeyboard() throws {
        #if targetEnvironment(simulator)
        launch()
        tab("配置")
        button("flow-profiles-add")
        let keyboard = app.keyboards.firstMatch
        let save = app.buttons["save-profile"].firstMatch
        let name = app.textFields["profile-name"].firstMatch
        let hidden = app.secureTextFields["profile-url"].firstMatch
        let visible = app.textFields["profile-url"].firstMatch
        func enter(_ field: XCUIElement, _ input: String) {
            XCTAssertTrue(field.waitForExistence(timeout:6))
            field.tap()
            field.typeText(input)
            XCTAssertTrue(keyboard.waitForExistence(timeout:6))
            XCTAssertLessThanOrEqual(field.frame.maxY,save.frame.minY + 1)
            XCTAssertLessThanOrEqual(save.frame.maxY,keyboard.frame.minY + 1)
        }
        enter(name, "Profile")
        enter(hidden, "https://example.invalid")
        button("显示")
        XCTAssertEqual(visible.value as? String, "https://example.invalid")
        button("隐藏")
        XCTAssertTrue(hidden.waitForExistence(timeout:5))
        hidden.typeText("/path")
        button("显示")
        XCTAssertEqual(visible.value as? String, "https://example.invalid/path")
        XCTAssertTrue(keyboard.exists)
        button("文本")
        let body = app.descendants(matching:.any)["profile-text"].firstMatch
        XCTAssertTrue(body.waitForExistence(timeout:5))
        XCTAssertTrue(body.isHittable)
        body.tap()
        body.typeText("discard")
        XCTAssertTrue(keyboard.waitForExistence(timeout:6))
        XCTAssertTrue(save.isEnabled)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        button("取消")
        XCTAssertTrue(save.waitForNonExistence(timeout:6))
        XCTAssertTrue(keyboard.waitForNonExistence(timeout:6))
        checkTab("profiles")
        verifyRootHeader("flow-profiles-add")

        // A fresh sheet must not inherit the dismissed name, URL or text.
        button("flow-profiles-add")
        XCTAssertTrue(hidden.waitForExistence(timeout:6))
        XCTAssertNotEqual(name.value as? String, "Profile")
        XCTAssertFalse(save.isEnabled)
        button("文本")
        XCTAssertTrue(body.waitForExistence(timeout:5))
        XCTAssertFalse(save.isEnabled)
        button("取消")
        verifyRootHeader("flow-profiles-add")
        #endif
    }

    func testDelayAndInvalidUpdate() throws {
        #if targetEnvironment(simulator)
        launch()
        if !contains("Flow Lab",wait:2) {
            app.open(URL(string:"clash-verge://install-config?name=Flow%20Lab&url=http%3A%2F%2F127.0.0.1%3A18080%2Fsub%3Fios")!)
            button("save-profile")
            XCTAssertTrue(contains("Flow Lab",wait:12))
        }
        tab("设置")
        let delay = app.buttons.matching(NSPredicate(format:"label CONTAINS %@", "延迟测试地址")).firstMatch
        XCTAssertTrue(delay.waitForExistence(timeout:6))
        delay.tap()
        let field = app.descendants(matching:.any).matching(identifier:"address-input").firstMatch
        XCTAssertTrue(field.waitForExistence(timeout:8))
        button("clear-address")
        field.tap()
        field.typeText("http://127.0.0.1:18080/direct")
        XCTAssertEqual(field.value as? String, "http://127.0.0.1:18080/direct")
        button("保存")
        tab("代理")
        button("benchmark")
        let result = app.buttons["测速 回环 C · TLS"].firstMatch
        let ready = XCTNSPredicateExpectation(predicate:NSPredicate(format:"value CONTAINS %@", "ms"),object:result)
        XCTAssertEqual(XCTWaiter.wait(for:[ready],timeout:14),.completed)
        capture("iOS-Delay")
        app.open(URL(string:"clash-verge://install-config?url=http%3A%2F%2F127.0.0.1%3A18080%2Fbroken")!)
        button("save-profile")
        XCTAssertTrue(contains("未识别到",wait:9))
        button("取消")
        tab("首页")
        XCTAssertTrue(contains("Flow Lab"))
        #else
        throw XCTSkip("Requires loopback server.")
        #endif
    }

    // On an isolated simulator import the single synthetic node PNG exported
    // by the Android test, with permission to add photos granted to this app.
    func testVLESSAlbumAndShare() throws {
        #if targetEnvironment(simulator)
        launch()
        tab("配置")
        button("qr_scan")
        button("qr_album",wait:25)
        let photo = app.images.matching(identifier:"PXGGridLayout-Info").firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout:45))
        photo.tap()
        let address = app.staticTexts["qr-address"].firstMatch
        XCTAssertTrue(address.waitForExistence(timeout:60))
        XCTAssertEqual(address.label,"vless://••••••@192.0.2.18:443")
        XCTAssertTrue(contains("确认添加节点",wait:12))
        // Wait for the photo picker and confirmation sheet transitions.
        XCTAssertTrue(app.buttons["qr-rescan"].firstMatch.waitForExistence(timeout:10))
        Thread.sleep(forTimeInterval:0.9)
        capture("Node-Confirm")
        button("qr-rescan")
        button("qr_album",wait:25)
        XCTAssertTrue(photo.waitForExistence(timeout:45))
        photo.tap()
        XCTAssertTrue(address.waitForExistence(timeout:60))
        XCTAssertEqual(address.label,"vless://••••••@192.0.2.18:443")
        button("qr-reveal")
        let raw = address.label
        XCTAssertTrue(raw.hasPrefix("vless://00000000-0000-4000-8000-000000000001@192.0.2.18:443?"))
        XCTAssertTrue(raw.contains("sid=00001234"))
        XCTAssertTrue(raw.contains("security=reality") && raw.contains("flow=xtls-rprx-vision"))
        button("qr-reveal")
        XCTAssertEqual(address.label,"vless://••••••@192.0.2.18:443")
        button("qr-confirm")
        XCTAssertTrue(app.buttons["node-share"].firstMatch.waitForExistence(timeout:35))
        XCTAssertFalse(app.buttons["qr-share"].firstMatch.exists)
        Thread.sleep(forTimeInterval:1.4)
        capture("Node-Profile")
        button("node-share")
        XCTAssertTrue(contains("用另一台设备扫码添加此节点",wait:35))
        XCTAssertTrue(contains("测试中继 + / #1",wait:10))
        XCTAssertTrue(app.buttons["node-copy"].firstMatch.waitForExistence(timeout:20))
        Thread.sleep(forTimeInterval:0.7)
        capture("Node-Share")
        button("node-copy")
        XCTAssertTrue(contains("链接已复制",wait:12))
        button("qr-save")
        XCTAssertTrue(contains("图片已保存",wait:25))
        button("qr-send")
        let activity = app.otherElements["ActivityListView"].firstMatch
        XCTAssertTrue(activity.waitForExistence(timeout:9) || app.sheets.firstMatch.exists || app.collectionViews.firstMatch.exists)
        #endif
    }
    func testVLESSChoice() throws {
        #if targetEnvironment(simulator)
        launch()
        tab("配置")
        button("subscribe")
        button("文本")
        let field = app.descendants(matching:.any)["profile-text"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout:15))
        field.tap()
        field.typeText("vless://00000000-0000-4000-8000-000000000001@192.0.2.18:8080#Alpha\nvless://00000000-0000-4000-8000-000000000002@relay.example:8443?security=tls#Bravo")
        button("save-profile",wait:16)
        XCTAssertTrue(app.buttons["node-share"].firstMatch.waitForExistence(timeout:30))
        button("node-share",wait:20)
        let nodes = app.buttons.matching(identifier:"node-option")
        XCTAssertTrue(nodes.firstMatch.waitForExistence(timeout:25))
        XCTAssertEqual(nodes.count,2)
        capture("Node-Options")
        nodes.element(boundBy:1).tap()
        XCTAssertTrue(contains("用另一台设备扫码添加此节点",wait:25))
        XCTAssertTrue(contains("Bravo"))
        button("qr-back")
        XCTAssertTrue(nodes.firstMatch.waitForExistence(timeout:12))
        nodes.element(boundBy:0).tap()
        XCTAssertTrue(contains("用另一台设备扫码添加此节点",wait:25))
        XCTAssertTrue(contains("Alpha"))
        button("qr-back")
        button("node-back")
        XCTAssertTrue(app.buttons["qr_scan"].firstMatch.waitForExistence(timeout:16))
        #endif
    }
    func testOfflineImport() throws {
        launch()
        tab("配置")
        button("添加订阅")
        button("文本")
        button("填入直连示例")
        button("save-profile")
        XCTAssertTrue(contains("仅直连",wait:12))
    }
    func testRemoteResources() throws {
        #if targetEnvironment(simulator)
        launch()
        app.open(URL(string:"vergeflow://import?name=Flow%20Resource&url=http%3A%2F%2F127.0.0.1%3A18084%2Fconfig%3Fios")!)
        button("save-profile")
        XCTAssertTrue(contains("Flow Resource",wait:15))
        let card = app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@", "Flow Resource")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout:6))
        card.tap()
        tab("首页")
        XCTAssertTrue(contains("连接后加载节点"))
        button("内核自检")
        XCTAssertTrue(contains("配置与内核自检通过，共 2 个节点",wait:25))
        capture("iOS-Resources")
        button("好")
        XCTAssertTrue(contains("未连接"))
        #else
        throw XCTSkip("Loopback resources require a simulator.")
        #endif
    }
}

extension FlowUITests {
    func testSubscriptionErrors() throws {
        #if targetEnvironment(simulator)
        launch()
        app.open(URL(string:"vergeflow://import?url=http%3A%2F%2F127.0.0.1%3A18080%2Fdenied")!)
        button("save-profile")
        XCTAssertTrue(contains("服务端拒绝了订阅令牌",wait:12))
        XCTAssertFalse(contains("NEVER-ECHO-FIXTURE",wait:1))
        capture("iOS-Denied")
        button("取消")
        tab("配置")
        button("添加订阅")
        button("sample-link")
        XCTAssertTrue(contains("httpbingo.org"))
        capture("iOS-Demo")
        button("清空")
        button("取消")
        #else
        throw XCTSkip("Requires loopback server.")
        #endif
    }

    func testLanguageSwitch() throws {
        // Uses an isolated, English-language simulator app installation.
        app.launchArguments = ["-AppleLanguages","(en)","-AppleLocale","en_US"]
        app.launch()
        XCTAssertTrue(tabButton("Settings").waitForExistence(timeout:15))
        tab("Settings")
        button("select-language")
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout:6))
        capture("iOS-Languages")
        button("lang-zh-Hans")
        XCTAssertTrue(tabButton("设置").waitForExistence(timeout:8))
        verifyRootHeader("flow-settings-info")
        button("flow-settings-info")
        XCTAssertTrue(app.navigationBars.buttons["返回"].waitForExistence(timeout:6))
        popDetail()
        verifyRootHeader("flow-settings-info")
        app.terminate()
        app.launch()
        XCTAssertTrue(tabButton("设置").waitForExistence(timeout:10))
        tab("设置")
        button("select-language")
        button("lang-system")
        XCTAssertTrue(tabButton("Settings").waitForExistence(timeout:8))
        tab("Home")
        capture("iOS-English")
        openHeaderEditor("flow-home-add", cancel:"Cancel")
    }

}

extension FlowUITests {
    // The test bundle has its own reference to the source catalogs.
    // A missing, fallback or reordered label in the installed app must be visible.
    func testAllLanguages() throws {
        try checkLanguages(withProfile:false)
    }

    // Run on an empty simulator or after testArabicLiveLabels, with the app
    // language set to System, and with the local fixtures still running.
    func testAllLanguagePages() throws {
        #if targetEnvironment(simulator)
        launch()
        if !contains("Flow UI",wait:1) {
            app.open(URL(string:"clash-verge://install-config?name=Flow%20UI&url=http%3A%2F%2F127.0.0.1%3A18080%2Fsub-labels%3Fios")!)
            button("save-profile")
            XCTAssertTrue(contains("Flow UI",wait:16))
            tab("代理")
            button("Line-新加坡-02")
            XCTAssertTrue(waitForSelection("Line-新加坡-02"))
        }
        app.terminate()
        try checkLanguages(withProfile:true)
        #else
        throw XCTSkip("Requires a disposable simulator and loopback fixtures.")
        #endif
    }

    private func checkLanguages(withProfile: Bool) throws {
        #if targetEnvironment(simulator)
        let bundle = Bundle(for: FlowUITests.self)
        func table(_ tag: String) throws -> [String:String] {
            let url = try XCTUnwrap(bundle.url(forResource:tag,withExtension:"json",subdirectory:"strings"))
            return try JSONDecoder().decode([String:String].self,from:Data(contentsOf:url))
        }
        let tags = try table("languages").keys.sorted()
        XCTAssertEqual(tags.count,45)
        continueAfterFailure = true
        for tag in tags {
            let words = try table(tag)
            let labels = try ["home","proxies","profiles","settings"].map { try XCTUnwrap(words[$0]) }
            app.launchArguments = ["-AppleLanguages","(\(tag))","-AppleLocale",tag]
            app.launch()
            let bar = app.buttons["flow-tab-home"].firstMatch
            guard bar.waitForExistence(timeout:15) else {
                XCTFail("Unable to open tabs for \(tag)")
                app.terminate()
                continue
            }
            let tabs = labels.map { tabButton($0) }
            if tabs.allSatisfy({ $0.exists }) {
                let positions = tabs.map { $0.frame.midX }
                let rtl = ["ar","fa","he","ur"].contains(tag)
                XCTAssertEqual(Set(positions).count,4,tag)
                XCTAssertEqual(positions,rtl ? positions.sorted(by: >) : positions.sorted(),tag)
            } else {
                XCTFail("Missing tabs for \(tag). Expected \(labels), failed to match identifiers and labels")
            }
            func check(_ screen:String, _ key:String) throws {
                let expected = try XCTUnwrap(words[key])
                XCTAssertTrue(contains(expected,wait:5),"\(tag) \(screen) missing \(key)")
                if !["zh-Hans","zh-Hant","ja"].contains(tag) {
                    verifyNoHan(tag + "-" + screen)
                }
            }
            if withProfile { try check("home","generated_group") }
            capture("iOS-lang-" + tag)
            if withProfile {
                rootTab("proxies").tap()
                try check("proxies","auto_test")
                rootTab("profiles").tap()
                try check("profiles","subscribe")
                button(try XCTUnwrap(words["subscribe"]))
                let link = app.descendants(matching:.any).matching(identifier:"profile-url").firstMatch
                XCTAssertTrue(link.waitForExistence(timeout:8),tag)
                XCTAssertEqual(link.placeholderValue,words["address"],tag)
                try check("import","subscription")
                button(try XCTUnwrap(words["cancel"]))
                rootTab("settings").tap()
                try check("settings","language")
                print("Checked language pages \(tag)")
            }
            app.terminate()
        }
        #else
        throw XCTSkip("Requires a disposable simulator with language set to System.")
        #endif
    }
}

extension FlowUITests {
    /// The optional host capture script compares frames from the simulator while
    /// a press is in progress. This test never touches the system pasteboard.
    func testTouchAppearance() throws {
        #if targetEnvironment(simulator)
        launch()
        let marker = FileManager.default.temporaryDirectory.appendingPathComponent("flow-touch.json")
        defer { try? FileManager.default.removeItem(at:marker) }
        func probe(_ id: String, _ name: String) throws {
            let element = app.buttons[id].firstMatch
            XCTAssertTrue(element.waitForExistence(timeout:8),id)
            let frame = element.frame
            let w = app.frame.width
            let values: [String:Any] = ["name":name,"screen":w,"x":frame.minX,"y":frame.minY,
                                       "width":frame.width,"height":frame.height,"time":Date().timeIntervalSince1970]
            try JSONSerialization.data(withJSONObject:values).write(to:marker,options:.atomic)
            Thread.sleep(forTimeInterval:1.6)
            element.press(forDuration:2.5)
            Thread.sleep(forTimeInterval:0.5)
        }
        try probe("flow-tab-home","home")
        try probe("全局","mode")
        button("规则")
        try probe("flow-tab-profiles","profiles")
        try probe("添加订阅","add")
        try probe("文本","text")
        try probe("填入直连示例","example")
        button("取消")
        tab("设置")
        try probe("select-language","language")
        XCTAssertTrue(app.buttons["lang-system"].waitForExistence(timeout:10))
        try probe("lang-system","system")
        #else
        throw XCTSkip("Use an isolated simulator.")
        #endif
    }
}

extension FlowUITests {
    private func rootTab(_ key: String) -> XCUIElement {
        app.buttons["flow-tab-" + key].firstMatch
    }
    private func checkTab(_ key: String, file: StaticString = #filePath, line: UInt = #line) {
        let target = rootTab(key)
        XCTAssertTrue(target.waitForExistence(timeout:12), key, file:file, line:line)
        let active = XCTNSPredicateExpectation(predicate:NSPredicate(format:"selected == YES"), object:target)
        XCTAssertEqual(XCTWaiter.wait(for:[active],timeout:6), .completed, key, file:file, line:line)
        let visible = app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH 'flow-tab-' AND selected == YES"))
        XCTAssertEqual(visible.count,1, "Only the selected tab should be marked", file:file, line:line)
    }
    private func glide(_ start: CGVector, _ end: CGVector) {
        app.coordinate(withNormalizedOffset:start).press(forDuration:0.06,
            thenDragTo:app.coordinate(withNormalizedOffset:end),withVelocity:.fast,thenHoldForDuration:0.08)
    }
    private func across(_ left: Bool) {
        glide(CGVector(dx:left ? 0.83 : 0.17,dy:0.45),
              CGVector(dx:left ? 0.17 : 0.83,dy:0.45))
    }
    private func scrub(from: String, to: String) {
        let center = CGVector(dx:0.5,dy:0.5)
        let start = rootTab(from).coordinate(withNormalizedOffset:center)
        let end = rootTab(to).coordinate(withNormalizedOffset:center)
        start.press(forDuration:0.1,thenDragTo:end,withVelocity:.slow,thenHoldForDuration:0.18)
    }

    func testTabNavigation() throws {
        launch()
        checkTab("home")
        across(false)
        checkTab("home")
        across(true)
        checkTab("proxies")
        capture("iOS-SwipeNodes")
        across(true)
        checkTab("profiles")
        XCTAssertTrue(app.buttons["添加订阅"].firstMatch.waitForExistence(timeout:5))
        across(true)
        checkTab("settings")
        across(true)
        checkTab("settings")
        let language = app.buttons["select-language"].firstMatch
        XCTAssertTrue(language.waitForExistence(timeout:8))
        let system = app.staticTexts["系统"].firstMatch
        XCTAssertTrue(system.exists)
        XCTAssertGreaterThan(language.frame.midY,system.frame.midY)
        capture("iOS-System")
        glide(CGVector(dx:0.5,dy:0.76),CGVector(dx:0.5,dy:0.34))
        checkTab("settings")
        across(false)
        checkTab("profiles")
        scrub(from:"profiles",to:"home")
        checkTab("home")
        scrub(from:"home",to:"settings")
        checkTab("settings")
        rootTab("proxies").tap()
        checkTab("proxies")
        scrub(from:"proxies",to:"profiles")
        checkTab("profiles")
        rootTab("home").tap()
        checkTab("home")
        capture("iOS-Glass")
    }

    func testRightToLeftTabs() throws {
        app.launchArguments = ["-AppleLanguages","(ar)","-AppleLocale","ar_SA"]
        app.launch()
        checkTab("home")
        XCTAssertGreaterThan(rootTab("home").frame.midX,rootTab("settings").frame.midX)
        across(false)
        checkTab("proxies")
        scrub(from:"proxies",to:"settings")
        checkTab("settings")
        capture("iOS-RTLSystem")
        across(true)
        checkTab("profiles")
        scrub(from:"profiles",to:"home")
        checkTab("home")
    }
}


extension FlowUITests {
    private func verifyRootHeader(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let action = app.buttons[id].firstMatch
        XCTAssertTrue(action.waitForExistence(timeout:8), file:file, line:line)
        XCTAssertTrue(action.isHittable, "Header blocked: \(id)", file:file, line:line)
        XCTAssertFalse(app.navigationBars.firstMatch.exists, "A tab root still has a system navigation bar", file:file, line:line)
        XCTAssertFalse(app.staticTexts["返回"].firstMatch.exists, file:file, line:line)
    }
    private func openHeaderEditor(_ id: String, cancel: String = "取消") {
        verifyRootHeader(id)
        // Target the actual top action, never the similarly labelled empty-state button.
        app.buttons[id].firstMatch.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).tap()
        XCTAssertTrue(app.buttons["save-profile"].firstMatch.waitForExistence(timeout:8))
        button(cancel)
        verifyRootHeader(id)
    }
    private func popDetail() {
        let back = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(back.waitForExistence(timeout:6))
        back.tap()
    }

    func testLanguageKeepsSettingsPosition() throws {
        launch()
        tab("设置")
        let link = app.buttons["select-language"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout:8))
        let initial = link.frame.midY
        app.swipeUp()
        let before = link.frame.midY
        try XCTSkipIf(initial - before < 40, "Use an iPhone with scrollable Settings")
        XCTAssertTrue(link.isHittable)
        link.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout:8))
        search.tap()
        search.typeText("zh-Hant")
        button("lang-zh-Hant")
        XCTAssertTrue(tabButton("設定").waitForExistence(timeout:8))
        verifyRootHeader("flow-settings-info")
        XCTAssertTrue(tabButton("設定").isSelected)
        XCTAssertTrue(link.label.contains("語言"))
        // Both Chinese layouts have similar row heights. A recreated pager
        // would put the language row back at its original, unscrolled position.
        XCTAssertEqual(link.frame.midY, before, accuracy:16)
        link.tap()
        button("lang-system")
        XCTAssertTrue(tabButton("设置").waitForExistence(timeout:8))
        XCTAssertEqual(link.frame.midY, before, accuracy:16)
    }

    func testLanguageBackKeepsHeadersInteractive() throws {
        launch()
        tab("设置")
        button("select-language")
        XCTAssertTrue(app.buttons["lang-system"].waitForExistence(timeout:8))
        popDetail()
        verifyRootHeader("flow-settings-info")
        capture("Settings-after-language-back")
        button("flow-settings-info")
        XCTAssertTrue(app.navigationBars["关于 Verge Flow"].waitForExistence(timeout:6))
        popDetail()
        button("select-language")
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout:6))
        popDetail()
        tab("配置")
        openHeaderEditor("flow-profiles-add")
        tab("首页")
        capture("Home-after-language-back")
        openHeaderEditor("flow-home-add")
        button("flow-home-events")
        XCTAssertTrue(app.navigationBars["运行记录"].waitForExistence(timeout:6))
        popDetail()
        verifyRootHeader("flow-home-add")
        tab("设置")
        button("select-language")
        XCTAssertTrue(app.buttons["lang-system"].waitForExistence(timeout:8))
        tab("首页")
        verifyRootHeader("flow-home-add")
    }

    func testNavigationAndSheets() throws {
        launch()
        tab("设置")
        checkTab("settings")
        button("select-language")
        XCTAssertTrue(app.buttons["lang-system"].waitForExistence(timeout:8))
        capture("iOS-GlassLanguages")
        // Finish at the far edge at normal speed, after the navigation
        // transition has had time to track the full drag.
        let edge = app.coordinate(withNormalizedOffset:CGVector(dx:0.01,dy:0.48))
        edge.press(forDuration:0.1,
                   thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.94,dy:0.48)),
                   withVelocity:.slow,thenHoldForDuration:0.15)
        XCTAssertTrue(app.buttons["select-language"].waitForExistence(timeout:6))
        checkTab("settings")
        tab("配置")
        button("添加订阅")
        XCTAssertTrue(app.buttons["save-profile"].waitForExistence(timeout:8))
        across(true)
        XCTAssertTrue(app.buttons["save-profile"].exists)
        button("取消")
        checkTab("profiles")
        tab("首页")
        checkTab("home")
        openHeaderEditor("flow-home-add")
    }
}


extension FlowUITests {
    func testBottomClearance() throws {
        launch()
        tab("设置")
        checkTab("settings")
        capture("iOS-System")
        glide(CGVector(dx:0.51,dy:0.78),CGVector(dx:0.51,dy:0.32))
        Thread.sleep(forTimeInterval:0.75)
        capture("iOS-GlassScroll")
        let about = app.buttons["flow-settings-about"].firstMatch
        XCTAssertTrue(about.waitForExistence(timeout:5))
        XCTAssertTrue(about.isHittable)
        XCTAssertLessThan(about.frame.maxY,rootTab("settings").frame.minY)
        about.tap()
        XCTAssertTrue(contains("iOS · 1.0.0"))
    }
}

extension FlowUITests {
    // Run on an empty simulator with qa/serve.sh. A single live switch must
    // update the event history too, not just the four tab titles.
    private func verifyNoHan(_ screen: String, file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate(format: "label MATCHES %@", #"(?s).*[\u3400-\u9fff].*"#)
        let fields = app.descendants(matching:.any).matching(predicate).allElementsBoundByIndex
        // UIKit exposes nonvisual accessibility names for its scroll bars
        // and toolbars in the device language even after an in-app switch.
        let controls: Set<XCUIElement.ElementType> = [.button,.staticText,.searchField,.textField,.textView,.secureTextField,.switch,.link]
        let visible = fields.filter { controls.contains($0.elementType) && $0.frame.intersects(app.frame) && !$0.frame.isEmpty }
        if !visible.isEmpty { capture("iOS-audit-" + screen) }
        let previous = continueAfterFailure
        continueAfterFailure = true
        defer { continueAfterFailure = previous }
        XCTAssertTrue(visible.isEmpty, "\(screen): \(visible.map(\.label).prefix(6))",file:file,line:line)
    }

    func testArabicLiveLabels() throws {
        #if targetEnvironment(simulator)
        launch()
        app.open(URL(string:"clash-verge://install-config?name=Flow%20UI&url=http%3A%2F%2F127.0.0.1%3A18080%2Fsub-labels%3Fios")!)
        button("save-profile")
        XCTAssertTrue(contains("Flow UI",wait:16))
        tab("代理")
        button("Line-新加坡-02")
        XCTAssertTrue(waitForSelection("Line-新加坡-02"))
        tab("设置")
        button("select-language")
        button("lang-ar")
        XCTAssertTrue(tabButton("الإعدادات").waitForExistence(timeout:8))
        XCTAssertTrue(contains("لغة"))
        verifyNoHan("settings")
        capture("iOS-ArabicSettings")
        tab("الرئيسية")
        XCTAssertTrue(contains("سنغافورة"))
        XCTAssertTrue(contains("اختيار الخادم"))
        verifyNoHan("home")
        capture("iOS-ArabicHome")
        button("سجل الأحداث")
        XCTAssertTrue(contains("تم تغيير الخادم"))
        verifyNoHan("events")
        capture("iOS-ArabicEvents")
        app.navigationBars.buttons.firstMatch.tap()
        tab("الخوادم")
        XCTAssertTrue(contains("اختبار تلقائي"))
        XCTAssertTrue(contains("مباشر"))
        verifyNoHan("proxies")
        capture("iOS-ArabicNodes")
        button("قواعد التوجيه")
        XCTAssertTrue(contains("اختيار الخادم"))
        verifyNoHan("rules")
        capture("iOS-ArabicRules")
        app.navigationBars.buttons.firstMatch.tap()
        tab("الملفات")
        XCTAssertTrue(contains("Flow UI"))
        verifyNoHan("profiles")
        capture("iOS-ArabicProfiles")
        button("إضافة اشتراك")
        let address = app.descendants(matching:.any).matching(identifier:"profile-url").firstMatch
        XCTAssertTrue(address.waitForExistence(timeout:10))
        XCTAssertEqual(address.placeholderValue,"رابط الاشتراك")
        verifyNoHan("editor")
        capture("iOS-ArabicImport")
        button("إلغاء")
        tab("الإعدادات")
        button("select-language")
        button("lang-system")
        XCTAssertTrue(tabButton("代理").waitForExistence(timeout:8))
        tab("代理")
        XCTAssertTrue(waitForSelection("Line-新加坡-02"))
        #else
        throw XCTSkip("Requires loopback fixtures.")
        #endif
    }
}


extension FlowUITests {
    // Require an offline, disconnected simulator. Exercise the real bindings
    // via both the setting label and the track, restoring the original states.
    func testSettingsSwitches() throws {
        #if targetEnvironment(simulator)
        for rtl in [false,true] {
            let lang = rtl ? "ar" : "zh-Hans"
            app.launchArguments = ["-AppleLanguages","(\(lang))","-AppleLocale",lang]
            app.launch()
            let settings = rootTab("settings")
            XCTAssertTrue(settings.waitForExistence(timeout:15))
            settings.tap()
            let ipv6 = app.switches["flow-switch-ipv6"].firstMatch
            let close = app.switches["flow-switch-close"].firstMatch
            XCTAssertTrue(ipv6.waitForExistence(timeout:6))
            XCTAssertTrue(close.exists)
            func value(_ control:XCUIElement) -> Bool { (control.value as? String) == "1" }
            let start = value(ipv6)
            let other = value(close)
            let prefix = "iOS-Switch-" + lang
            capture(prefix + (start ? "-on" : "-off"))
            // The accessible switch spans the entire list row. Its trailing
            // inset is outside the native thumb's hit area.
            let trackWidth: CGFloat
            if #available(iOS 26.0, *) { trackWidth = UISwitch().intrinsicContentSize.width }
            else { trackWidth = 52 }
            let trackInset = 18 + trackWidth / 2
            let trackX = rtl ? ipv6.frame.minX + trackInset : ipv6.frame.maxX - trackInset
            func point(_ x:CGFloat, _ y:CGFloat) -> XCUICoordinate {
                app.coordinate(withNormalizedOffset:.zero).withOffset(CGVector(dx:x,dy:y))
            }
            point(trackX,ipv6.frame.midY).tap()
            XCTAssertEqual(value(ipv6),!start)
            XCTAssertEqual(value(close),other)
            // The accessibility value changes before the visual transition ends.
            Thread.sleep(forTimeInterval:0.35)
            capture(prefix + (start ? "-off" : "-on"))
            // Exercise drags in both directions even on a fresh installation.
            for target in [start, !start] {
                let step:CGFloat = (rtl != target) ? 16 : -16
                let y = ipv6.frame.midY
                point(trackX-step,y).press(forDuration:0.25,thenDragTo:point(trackX+step,y),
                    withVelocity:.slow,thenHoldForDuration:0.15)
                XCTAssertTrue(settings.isSelected)
                XCTAssertEqual(value(ipv6),target)
            }
            point(trackX,ipv6.frame.midY).tap()
            XCTAssertEqual(value(ipv6),start)
            let labelX = rtl ? ipv6.frame.maxX-55 : ipv6.frame.minX+55
            point(labelX,close.frame.midY).tap()
            XCTAssertEqual(value(close),!other)
            point(trackX,close.frame.midY).tap()
            XCTAssertEqual(value(close),other)
            XCTAssertEqual(value(ipv6),start)
            app.terminate()
        }
        #else
        throw XCTSkip("Requires a disconnected simulator.")
        #endif
    }
}
