import XCTest

@MainActor
final class JourneyTests: XCTestCase {
    private var app: XCUIApplication!
    private func start() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-isolatedUITest","-AppleLanguages","(zh-Hans)","-AppleLocale","zh_CN"]
        app.launch()
        XCTAssertTrue(app.buttons["menu"].waitForExistence(timeout:15))
    }
    private func tap(_ key: String) {
        let element = app.buttons[key].firstMatch
        XCTAssertTrue(element.waitForExistence(timeout:6),"按钮 \(key)")
        for _ in 0..<3 where !element.isHittable { app.swipeUp() }
        element.tap()
    }
    private func field(_ id: String, _ text: String) {
        let element = app.textFields[id].firstMatch
        XCTAssertTrue(element.waitForExistence(timeout:6),"输入框 \(id)")
        if !element.isHittable { app.swipeUp() }
        element.tap()
        element.typeText(text)
    }
    private func see(_ text: String) {
        XCTAssertTrue(app.staticTexts[text].firstMatch.waitForExistence(timeout:6),"未显示 \(text)")
    }
    private func openForm() {
        tap("menu")
        tap("menu-plus")
        see("手动添加快递单号")
    }
    private func back() {
        let item = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(item.waitForExistence(timeout:5))
        item.tap()
    }
    func testManualLifecycle() {
        start()
        openForm()
        field("manual-tracking","SF 100302")
        tap("manual-save")
        see("请填写取件码")
        field("manual-code","F-122")
        XCTAssertFalse(app.staticTexts["请填写取件码"].exists)
        field("manual-phone","13812340037")
        tap("manual-save")
        see("F-122")
        tap("pick")
        tap("undo")
        XCTAssertTrue(app.buttons["pick"].waitForExistence(timeout:5))
        app.scrollViews.firstMatch.swipeUp()
        let trash = app.buttons["delete-manual"]
        XCTAssertTrue(trash.isHittable)
        trash.tap()
        XCTAssertTrue(trash.label.contains("再次点击确认删除"))
        trash.tap()
        see("暂无待取件包裹")
    }
    func testTransitAndFilter() {
        start()
        openForm()
        field("manual-tracking","JD874311")
        tap("还在路上")
        field("manual-phone","0088")
        tap("manual-save")
        tap("change-code")
        field("edit-field","88-23")
        tap("edit-save")
        see("88-23")
        back()
        tap("取件码清单")
        tap("复制整组")
        tap("关闭")
        tap("menu")
        tap("menu-filter")
        field("keyword","nomatch")
        tap("apply-filter")
        see("没有匹配的包裹")
        tap("清除筛选")
        tap("tab-mine")
        tap("phones")
        tap("remark-0088")
        tap("edit-save")
        see("请填写备注")
        field("edit-field","test")
        XCTAssertFalse(app.staticTexts["请填写备注"].exists)
        tap("edit-save")
        see("test")
        tap("隐藏此尾号")
        tap("查看已隐藏尾号")
        tap("恢复显示")
        back()
        tap("tab-express")
        XCTAssertTrue(app.buttons["parcel-JD874311"].waitForExistence(timeout:6))
    }
    func testEmptyAndSettingsNavigation() {
        start()
        tap("category-transit")
        see("暂无在途包裹")
        tap("category-picked")
        see("暂无已取件包裹")
        tap("tab-channel")
        tap("add-jd")
        see("选择登录方式")
        tap("取消")
        tap("tab-mine")
        if ProcessInfo.processInfo.environment["EXPRESS_EXPECT_LOCAL"] == "1" {
            XCTAssertFalse(app.buttons["sync"].exists)
            XCTAssertTrue(app.buttons["local-sync-key"].waitForExistence(timeout:5))
            return
        }
        tap("sync")
        let base = app.textFields["base-url"]
        XCTAssertTrue(base.waitForExistence(timeout:6))
        XCTAssertTrue((base.value as? String ?? "").isEmpty || base.value as? String == base.placeholderValue)
        XCTAssertTrue(app.secureTextFields["api-key"].exists)
        XCTAssertEqual(app.textFields["owner-key"].value as? String,"default")
    }
}

extension JourneyTests {
    func testManualSourceAndImageSwitchPreservesDraft() {
        start()
        openForm()
        tap("source-picker")
        tap("source-xiaohongshu")
        tap("mode-screenshot")
        see("抖音商城截图导入")
        tap("mode-manual")
        XCTAssertTrue(app.buttons["source-picker"].label.contains("小红书"))
        field("manual-tracking","SF765439")
        tap("还在路上")
        tap("manual-save")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@", "小红书")).firstMatch.waitForExistence(timeout:6))
    }
    func testScreenshotEntryDoesNotReadPhotosUntilUserChooses() {
        start()
        tap("tab-channel")
        for source in ["jd","pdd","taobao"] { XCTAssertTrue(app.buttons["add-"+source].exists) }
        for source in ["douyin","1688"] { XCTAssertFalse(app.buttons["add-"+source].exists) }
        tap("mall-from-image")
        see("抖音商城截图导入")
        XCTAssertTrue(app.buttons["mall-select-image"].waitForExistence(timeout:5))
        XCTAssertFalse(app.buttons["manual-save"].exists)
        XCTAssertFalse(app.textFields["manual-tracking"].exists)
    }
}
