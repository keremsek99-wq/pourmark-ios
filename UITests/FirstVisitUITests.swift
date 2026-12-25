import StoreKitTest
import XCTest

/// Shared setup: the local StoreKit catalog, screenshots and waiting.
class JourneyCase: XCTestCase {
    static let output = URL(fileURLWithPath: "/tmp/pourmark-ui", isDirectory: true)
    var app: XCUIApplication!
    var store: SKTestSession!

    override func setUpWithError() throws {
        continueAfterFailure = false
        try? FileManager.default.createDirectory(at: Self.output, withIntermediateDirectories: true)
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        store = try SKTestSession(contentsOf: root.appendingPathComponent("Pro.storekit"))
        store.resetToDefaultState()
        store.clearTransactions()
        store.disableDialogs = true
        app = XCUIApplication()
    }

    override func tearDown() {
        if let run = testRun, run.totalFailureCount > 0 {
            capture("failure")
            // Named elements only, so the log keeps the front screen too.
            let named = app.debugDescription.split(separator: "\n")
                .filter { $0.contains("label:") || $0.contains("identifier:") }
                .map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
            try? named.write(to: Self.output.appendingPathComponent("failure.txt"),
                                            atomically: true, encoding: .utf8)
        }
        super.tearDown()
    }

    func capture(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: Self.output.appendingPathComponent(name + ".png"))
    }

    @discardableResult
    func wait(_ element: XCUIElement, _ note: String, _ seconds: TimeInterval = 10) -> XCUIElement {
        XCTAssertTrue(element.waitForExistence(timeout: seconds), "Missing: " + note)
        return element
    }

    func scroll(to element: XCUIElement, _ note: String) -> XCUIElement {
        // Short drags. A full swipe can fling past the field. Rows behind the
        // bottom bar count as hittable, so they must also sit above it.
        func ready() -> Bool {
            element.exists && element.isHittable && element.frame.maxY < app.frame.height * 0.85
        }
        for _ in 0..<20 where !ready() {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.45)),
                       withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        XCTAssertTrue(ready(), "Not reachable: " + note)
        return element
    }

    var offer: XCUIElement { app.buttons["pro.continueFree"] }

    /// Opens the keyboard, types and closes it again.
    func fill(_ label: String, _ text: String) {
        let field = scroll(to: app.textFields[label].firstMatch, label)
        field.tap()
        wait(app.keyboards.firstMatch, "keyboard for " + label)
        field.typeText(text)
        app.buttons["Done"].firstMatch.tap()
        XCTAssertEqual(field.value as? String, text, "Wrong number in " + label)
    }

    func unlockPro() {
        app.buttons["Privacy and purchases"].firstMatch.tap()
        wait(app.buttons["See what Pro includes"], "Pro entry", 20).tap()
        let buy = wait(app.buttons["pro.buy"], "price", 20)
        Thread.sleep(forTimeInterval: 2)
        capture("paywall")
        buy.tap()
        wait(app.staticTexts["Pro unlocked"], "unlocked Pro", 30)
    }
}

/// One person's first quote on a clean simulator: measure, price, preview the
/// client PDF, save, keep going free, then buy Pro and compare suppliers.
final class FirstVisitUITests: JourneyCase {
    @MainActor func testFirstQuote() throws {
        app.launch()
        let next = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Continue with'")).firstMatch
        wait(next, "calculator", 20).tap()

        let name = wait(app.textFields["Job name (required to save)"], "job name")
        name.tap()
        name.typeText("Back patio")
        app.buttons["Done"].firstMatch.tap()
        // Untouched prices start at zero. Typed digits must replace it.
        fill("Rate per yd³ in $", "150")
        fill("Delivery in $", "95")
        fill("Labor total in $", "450")
        fill("Markup in %", "15")
        capture("costs")

        wait(app.buttons["Quote details"], "quote step").tap()
        wait(app.buttons["Client PDF"], "client PDF").tap()
        wait(app.navigationBars["Client estimate"], "PDF preview", 20)
        XCTAssertTrue(app.buttons["Share client estimate"].exists)
        Thread.sleep(forTimeInterval: 1)
        capture("pdf")
        app.navigationBars["Client estimate"].buttons["Done"].tap()
        wait(app.navigationBars["Back patio"].buttons["Save"], "save").tap()

        wait(offer, "offer after the first quote", 20)
        capture("offer")
        offer.tap()
        XCTAssertTrue(offer.waitForNonExistence(timeout: 5))
        let saved = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Back patio'")).firstMatch
        wait(saved, "saved job")

        // The job survives a restart and the offer stays away.
        app.terminate()
        app.launch()
        wait(saved, "job after relaunch", 20)
        XCTAssertFalse(offer.waitForExistence(timeout: 6))

        unlockPro()
        app.terminate()
        app.launch()
        wait(saved, "job with Pro", 20).tap()
        let costs = wait(app.segmentedControls.buttons["Costs"].firstMatch, "costs step")
        costs.tap()
        let bids = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Compare supplier bids'")).firstMatch
        scroll(to: bids, "supplier bids").tap()
        wait(app.buttons["Add supplier"], "bid board")
        capture("bids")
    }
}

/// Real screens for the App Store page, with fictional names and prices.
final class StoreShotsUITests: JourneyCase {
    @MainActor func testStoreScreens() throws {
        app.launch()
        wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Continue with'")).firstMatch, "calculator", 20)
        Thread.sleep(forTimeInterval: 1)
        capture("calculator")
        unlockPro()
        app.terminate()

        app.launchArguments = ["--preview-store"]
        app.launch()
        let job = wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Backyard patio'")).firstMatch, "store job", 20)
        Thread.sleep(forTimeInterval: 1)
        capture("job")
        job.tap()
        wait(app.buttons["Client PDF"], "client PDF").tap()
        wait(app.navigationBars["Client estimate"], "PDF preview", 20)
        Thread.sleep(forTimeInterval: 3)
        capture("pdf")
        app.navigationBars["Client estimate"].buttons["Done"].tap()

        wait(app.segmentedControls.buttons["Costs"].firstMatch, "costs step").tap()
        let bids = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Compare supplier bids'")).firstMatch
        scroll(to: bids, "supplier bids").tap()
        wait(app.navigationBars["Supplier bids"], "bid board")
        app.swipeUp()
        Thread.sleep(forTimeInterval: 2)
        capture("bids")
        app.navigationBars["Supplier bids"].buttons["Done"].tap()

        scroll(to: app.buttons["Price by target margin"].firstMatch, "target margin").tap()
        wait(app.navigationBars["Target margin"], "margin sheet")
        Thread.sleep(forTimeInterval: 2)
        capture("margin")
        print("UINOTE: store screens saved")
    }
}
