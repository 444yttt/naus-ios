import XCTest

final class NAUSUITests: XCTestCase {
    private lazy var app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        app.launchArguments = ["-naus-ui-test", "-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launch()
    }

    private func capture(_ name: String) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    private func assertText(_ id: String, _ expected: String,
                            file: StaticString = #filePath, line: UInt = #line) {
        let text = app.staticTexts[id].firstMatch
        let match = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND label CONTAINS %@", expected),
                                              object: text)
        XCTAssertEqual(XCTWaiter.wait(for: [match], timeout: 5), .completed,
                       "\(id) does not contain \(expected)", file: file, line: line)
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[id].firstMatch
        _ = button.waitForExistence(timeout: 2)
        for _ in 0..<7 {
            if button.exists && button.isHittable { break }
            // Lazy rows can be absent until scrolled into view. Avoid scrolling the iPad sidebar.
            let parent = app.scrollViews.containing(.button, identifier: id).firstMatch
            let scroll: XCUIElement = parent.exists ? parent : app.scrollViews.allElementsBoundByIndex
                .filter { $0.isHittable }.max { $0.frame.width < $1.frame.width } ?? app
            if button.exists && button.frame.midY < scroll.frame.midY {
                scroll.swipeDown()
            } else {
                scroll.swipeUp()
            }
        }
        XCTAssertTrue(button.exists && button.isHittable, "操作できないボタン　\(id)", file: file, line: line)
        if button.exists && button.isHittable { button.tap() }
    }

    func testDisplayPreviewAndPin() {
        tap("nav.account")
        XCTAssertFalse(app.buttons["account.appearance"].exists)
        tap("account.switch")
        tap("nav.account")
        tap("account.appearance")
        tap("display.preset.打ち合わせ")
        tap("display.preview")
        XCTAssertTrue(app.buttons["selection.pending"].waitForExistence(timeout: 5))
        tap("display.closePreview")
        tap("display.apply")
        tap("この設定を適用")
        tap("display.pin")
        tap("固定")
        XCTAssertTrue(app.buttons["display.unlock"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["display.fetch"].exists)
        XCTAssertFalse(app.buttons["display.apply"].exists)
        tap("nav.back")
        tap("account.switch")
        XCTAssertTrue(app.buttons["selection.pending"].waitForExistence(timeout: 5))
    }

    func testCustomerTabsAndDocumentTree() {
        XCTAssertTrue(app.buttons["residence.timeline"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["studio.Orders"].exists)
        tap("tab.Collection")
        tap("collection.documents")
        tap("documents.category")
        tap("documents.place")
        tap("nav.back")
        tap("tab.Concierge")
        tap("tab.Selection")
        tap("selection.archive")
        tap("selection.approved")
        tap("selection.pending")
        XCTAssertTrue(app.buttons["selection.proposal.living-03"].waitForExistence(timeout: 4))
    }

    func testApprovalAndStudioQuote() {
        tap("tab.Selection")
        tap("selection.proposal.living-03")
        tap("proposal.review")
        tap("proposal.confirm")
        tap("proposal.done")
        tap("nav.back")
        tap("selection.approved")
        XCTAssertTrue(app.buttons["selection.proposal.living-03"].waitForExistence(timeout: 4))
        tap("nav.account")
        tap("account.switch")
        tap("studio.Orders")
        tap("orders.project.ichigaya")
        tap("quote.room.living-03")
        tap("quote.issue")
        XCTAssertTrue(app.buttons["発行"].waitForExistence(timeout: 4))
        app.buttons["発行"].firstMatch.tap()
        XCTAssertTrue(app.buttons["orders.project.ichigaya"].waitForExistence(timeout: 6))
        tap("nav.account")
        tap("account.switch")
        tap("residence.sale")
        XCTAssertTrue(app.buttons["sale.check.sofa"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["sale.generate"].exists)
    }

    func testReopeningConfirmationDoesNotApprove() {
        tap("tab.Selection")
        tap("selection.proposal.living-03")
        tap("proposal.review")
        tap("proposal.cancel")
        tap("nav.back")
        XCTAssertTrue(app.buttons["selection.proposal.living-03"].waitForExistence(timeout: 3))
    }

    func testDiningComparisonInTheFullApp() {
        tap("nav.account")
        tap("account.clip")
        assertText("clip.price", "3,604,000")
        assertText("clip.comparison", "−¥530,000")
        capture("01-Dining-4")
        tap("clip.chairs.6")
        assertText("clip.price", "4,134,000")
        assertText("clip.comparison", "＋¥530,000")
        capture("02-Dining-6")
        tap("clip.details")
        XCTAssertTrue(app.buttons["clip.memo.share"].waitForExistence(timeout: 4))
        assertText("clip.memo.plan", "6脚案")
        capture("06-Memo")
        tap("clip.memo.close")
        tap("clip.rehearse")
        XCTAssertTrue(app.buttons["demo.repeat"].waitForExistence(timeout: 5))
        tap("demo.close")
        XCTAssertTrue(app.buttons["account.clip"].waitForExistence(timeout: 5))
    }

    func testClipDirectToOrderCheck() {
        tap("nav.account")
        tap("account.clip")
        tap("clip.chairs.6")
        tap("clip.checkOrder")
        assertText("demo.ordered", "6脚")
        assertText("demo.received", "未着")
        tap("demo.compareWrong")
        assertText("demo.received", "4脚")
        XCTAssertFalse(app.buttons["order.release"].exists)
        tap("demo.repeat")
        assertText("demo.ordered", "6脚")
        assertText("demo.received", "未着")
        tap("demo.close")
        XCTAssertTrue(app.buttons["account.clip"].waitForExistence(timeout: 5))
    }

    func testDemoStopsAtMismatchThenReplays() {
        tap("nav.account")
        tap("account.demo")
        tap("demo.stage.awaiting")
        assertText("demo.ordered", "4脚")
        assertText("demo.received", "未着")
        tap("demo.compareWrong")
        assertText("demo.received", "6脚")
        XCTAssertTrue(app.buttons["demo.correct"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["order.release"].exists)
        capture("03-Quantity-hold")
        tap("demo.correct")
        assertText("demo.received", "4脚")
        XCTAssertTrue(app.buttons["order.release"].waitForExistence(timeout: 4))
        capture("04-Verified")
        tap("order.release")
        XCTAssertTrue(app.buttons["order.delivery"].waitForExistence(timeout: 4))
        capture("05-Released")
        tap("demo.repeat")
        XCTAssertTrue(app.buttons["demo.compareWrong"].waitForExistence(timeout: 4))
        tap("demo.list")
        tap("demo.stage.mismatch")
        XCTAssertTrue(app.buttons["demo.correct"].waitForExistence(timeout: 4))
        tap("demo.close")
        tap("nav.back")
        tap("tab.Selection")
        XCTAssertTrue(app.buttons["selection.proposal.dining-02"].waitForExistence(timeout: 4))
    }

    func testSixChairSelectionSurvivesReturningToSceneList() {
        tap("nav.account")
        tap("account.demo")
        tap("demo.clip")
        tap("clip.chairs.6")
        assertText("clip.price", "4,134,000")
        tap("clip.close")
        tap("demo.stage.awaiting")
        assertText("demo.ordered", "6脚")
        tap("demo.compareWrong")
        assertText("demo.received", "4脚")
        XCTAssertFalse(app.buttons["order.release"].exists)
        tap("demo.correct")
        assertText("demo.received", "6脚")
        tap("demo.repeat")
        assertText("demo.ordered", "6脚")
        assertText("demo.received", "未着")
        tap("demo.close")
    }
}
