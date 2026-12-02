import XCTest

/// Walks the real app against the real MR server (test account) and screenshots every screen.
/// Needs TEST_RUNNER_MR_TEST_USER / TEST_RUNNER_MR_TEST_PASS (uitest.yml passes them from repo secrets).
final class FlowTests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchEnvironment["MR_RESET"] = "1"
        if let s = ProcessInfo.processInfo.environment["MR_SERVER"] { app.launchEnvironment["MR_SERVER"] = s }
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func signIn() throws {
        let env = ProcessInfo.processInfo.environment
        guard let user = env["MR_TEST_USER"], let pass = env["MR_TEST_PASS"] else { throw XCTSkip("no test account") }
        app.launch()
        sleep(2)
        shot("01-signin")
        let u = app.textFields["username"]
        XCTAssertTrue(u.waitForExistence(timeout: 10))
        u.tap(); u.typeText(user)
        let p = app.secureTextFields["password"]
        p.tap(); p.typeText(pass)
        app.buttons["signin"].tap()
        XCTAssertTrue(app.tabBars.buttons["Characters"].waitForExistence(timeout: 20))
        sleep(2)
        dismissSavePassword()
        sleep(1)
    }

    /// iOS offers to save the password after sign-in (a system sheet over the app, run 2 on 2026-12-02); it blocks
    /// every tap until answered. It can be in the app's tree or SpringBoard's.
    private func dismissSavePassword() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<6 {
            for root in [app!, springboard] {
                let b = root.buttons["Not Now"]
                if b.exists { b.tap(); return }
            }
            sleep(1)
        }
    }

    /// iOS 26's floating tab bar: a plain .tap() on the tab bar button sometimes doesn't switch; tap its centre and
    /// retry until the tab is selected.
    private func tab(_ name: String) {
        let b = app.tabBars.buttons[name]
        for _ in 0..<3 {
            if b.exists { b.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
            sleep(1)
            if b.isSelected { return }
        }
    }

    func test1Tour() throws {
        try signIn()
        shot("02-home")
        tab("Characters")
        sleep(2)
        shot("03-characters")
        let mira = app.buttons["char-Mira Vale"]
        XCTAssertTrue(mira.waitForExistence(timeout: 10))
        mira.tap()
        sleep(2)
        shot("04-character")
        app.swipeUp()
        sleep(1)
        shot("05-character-scrolled")
        app.swipeDown()
        let start = app.buttons["start-story"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        XCTAssertTrue(app.textFields["composer"].waitForExistence(timeout: 15) || app.textViews["composer"].waitForExistence(timeout: 2))
        sleep(2)
        shot("06-chat-greeting")
        let composer = app.textFields["composer"].exists ? app.textFields["composer"] : app.textViews["composer"]
        composer.tap()
        composer.typeText("*I shake the rain from my coat and smile.* Sorry, I know it's late. Do you have a map of the Drowned Coast?")
        shot("07-chat-typing")
        app.buttons["send"].tap()
        sleep(1)
        shot("08-chat-thinking")
        let doneDeadline = Date().addingTimeInterval(90)
        while Date() < doneDeadline && app.buttons["stop"].exists { sleep(1) }
        sleep(1)
        app.tap()   // drop the keyboard
        sleep(1)
        shot("09-chat-reply")
        if app.buttons["swipe-next"].exists {
            app.buttons["swipe-next"].tap()
            sleep(2)
            shot("10-chat-rewriting")
            let d2 = Date().addingTimeInterval(90)
            while Date() < d2 && app.buttons["stop"].exists { sleep(1) }
            sleep(1)
            shot("11-chat-rewritten")
        }
        app.buttons["chat-memory"].tap()
        sleep(3)
        shot("12-memory")
        app.buttons["Chapters"].tap(); sleep(1); shot("13-memory-chapters")
        app.buttons["Characters"].firstMatch.tap(); sleep(1); shot("14-memory-characters")
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)
        app.buttons["chat-menu"].tap()
        sleep(1)
        shot("15-chat-menu")
        app.buttons["Look and feel"].tap()
        sleep(2)
        shot("16-appearance")
        app.buttons["Novel"].tap()
        sleep(1)
        shot("17-appearance-novel")
        app.buttons["Done"].tap()
        sleep(2)
        shot("18-chat-novel")
        app.buttons["chat-back"].tap()
        sleep(1)
        tab("Create")
        sleep(2)
        shot("19-create")
        tab("You")
        sleep(2)
        shot("20-settings")
        app.swipeUp(); sleep(1); shot("21-settings-scrolled")
        app.swipeUp(); sleep(1); shot("22-settings-more")
        if app.buttons["Usage and limits"].exists {
            app.buttons["Usage and limits"].tap(); sleep(3); shot("23-usage"); app.navigationBars.buttons.firstMatch.tap()
        }
        app.swipeDown(); app.swipeDown(); sleep(1)
        if app.buttons["theme-paper"].exists {
            app.buttons["theme-paper"].tap(); sleep(1); shot("24-theme-paper")
            tab("Stories"); sleep(2); shot("25-home-paper")
            tab("You"); sleep(1)
            app.buttons["theme-nocturne"].tap(); sleep(1)
        }
        tab("Stories")
        sleep(2)
        shot("26-home-after")
    }
}
