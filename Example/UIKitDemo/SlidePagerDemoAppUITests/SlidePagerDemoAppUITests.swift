import XCTest

@MainActor
final class SlidePagerDemoAppUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
    }

    func testInitialLaunchShowsHeaderTabsAndStatePill() {
        XCTAssertTrue(app.buttons["List"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Grid"].exists)
        XCTAssertTrue(app.buttons["Short"].exists)
        XCTAssertTrue(app.buttons["List 2"].exists)
        XCTAssertTrue(app.buttons["demo.toggleHeaderSize"].exists)

        let pillText = app.staticTexts["List · expanded"]
        XCTAssertTrue(pillText.waitForExistence(timeout: 3))
    }

    func testTabTapAndHorizontalSwipeSwitchPages() {
        let gridTab = app.buttons["Grid"]
        XCTAssertTrue(gridTab.waitForExistence(timeout: 5))
        gridTab.tap()

        XCTAssertTrue(app.staticTexts["Grid · expanded"].waitForExistence(timeout: 3))

        // Swipe left across the page area to advance to Short.
        let window = app.windows.firstMatch
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.65))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.65))
        start.press(forDuration: 0.05, thenDragTo: end)

        XCTAssertTrue(app.staticTexts["Short · expanded"].waitForExistence(timeout: 3))
    }

    func testVerticalDragCollapsesAndExpandsHeader() {
        XCTAssertTrue(app.staticTexts["List · expanded"].waitForExistence(timeout: 5))

        let window = app.windows.firstMatch
        let lower = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
        let upper = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
        lower.press(forDuration: 0.05, thenDragTo: upper)

        XCTAssertTrue(app.staticTexts["List · collapsed"].waitForExistence(timeout: 4))

        // Drag back down repeatedly until the header expands to its resting state.
        for _ in 0..<2 {
            let top = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30))
            let bottom = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
            top.press(forDuration: 0.05, thenDragTo: bottom)
            if app.staticTexts["List · expanded"].waitForExistence(timeout: 2) {
                break
            }
        }
        XCTAssertTrue(app.staticTexts["List · expanded"].exists)
    }

    func testConfigureMenuStickyStateAndHeaderlessMode() {
        let configureButton = app.buttons["demo.configureButton"]
        XCTAssertTrue(configureButton.waitForExistence(timeout: 5))
        configureButton.tap()

        let stickyMenu = app.buttons["Sticky state"]
        XCTAssertTrue(stickyMenu.waitForExistence(timeout: 3))
        stickyMenu.tap()

        let collapsedAction = app.buttons["Collapsed"]
        XCTAssertTrue(collapsedAction.waitForExistence(timeout: 3))
        collapsedAction.tap()
        XCTAssertTrue(app.staticTexts["List · collapsed"].waitForExistence(timeout: 3))

        configureButton.tap()
        XCTAssertTrue(stickyMenu.waitForExistence(timeout: 3))
        stickyMenu.tap()
        let expandedAction = app.buttons["Expanded"]
        XCTAssertTrue(expandedAction.waitForExistence(timeout: 3))
        expandedAction.tap()
        XCTAssertTrue(app.staticTexts["List · expanded"].waitForExistence(timeout: 3))

        configureButton.tap()
        let removeHeader = app.buttons["Remove header"]
        XCTAssertTrue(removeHeader.waitForExistence(timeout: 3))
        removeHeader.tap()

        XCTAssertFalse(app.buttons["demo.toggleHeaderSize"].exists)
        XCTAssertTrue(app.staticTexts["List · collapsed"].waitForExistence(timeout: 3))
    }

    func testActiveTabRetapScrollsCollapsedHeaderBackToExpanded() {
        XCTAssertTrue(app.staticTexts["List · expanded"].waitForExistence(timeout: 5))

        let window = app.windows.firstMatch
        let lower = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
        let upper = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
        lower.press(forDuration: 0.05, thenDragTo: upper)

        XCTAssertTrue(app.staticTexts["List · collapsed"].waitForExistence(timeout: 4))

        // Tapping the already-active List tab scrolls back to top and expands the header.
        let listTab = app.buttons["List"]
        XCTAssertTrue(listTab.waitForExistence(timeout: 3))
        listTab.tap()

        XCTAssertTrue(app.staticTexts["List · expanded"].waitForExistence(timeout: 4))
    }

    func testNestedHorizontalCarouselScrollsWithoutSwitchingPage() {
        XCTAssertTrue(app.staticTexts["List · expanded"].waitForExistence(timeout: 5))
        let carousel = app.collectionViews["demo.carousel"]
        XCTAssertTrue(carousel.waitForExistence(timeout: 4))

        // Swiping left on the carousel should scroll cards while staying on the List page.
        let start = carousel.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
        let end = carousel.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)

        XCTAssertTrue(app.staticTexts["List · expanded"].waitForExistence(timeout: 3))
    }

    func testChildPageViewControllerTakesHorizontalPriorityAndHandsOffAtEdges() {
        let deckTab = app.buttons["Deck"]
        XCTAssertTrue(deckTab.waitForExistence(timeout: 5))
        deckTab.tap()

        XCTAssertTrue(app.staticTexts["Deck · expanded"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Deck 1 of 3"].waitForExistence(timeout: 3))

        let window = app.windows.firstMatch
        let right = window.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.65))
        let left = window.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.65))

        // Swipe left inside child UIPageViewController: child advances 1 -> 2 -> 3 while staying on Deck tab.
        right.press(forDuration: 0.05, thenDragTo: left)
        XCTAssertTrue(app.staticTexts["Deck 2 of 3"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Deck · expanded"].exists)

        right.press(forDuration: 0.05, thenDragTo: left)
        XCTAssertTrue(app.staticTexts["Deck 3 of 3"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Deck · expanded"].exists)

        // Swipe left at child's last sub-page: hands off to next parent tab (List 2).
        right.press(forDuration: 0.05, thenDragTo: left)
        XCTAssertTrue(app.staticTexts["List 2 · expanded"].waitForExistence(timeout: 3))

        // Swipe right back onto Deck (still on Deck 3 of 3), then back to Deck 1 of 3, then hand off to Short.
        left.press(forDuration: 0.05, thenDragTo: right)
        XCTAssertTrue(app.staticTexts["Deck · expanded"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Deck 3 of 3"].waitForExistence(timeout: 3))

        left.press(forDuration: 0.05, thenDragTo: right)
        XCTAssertTrue(app.staticTexts["Deck 2 of 3"].waitForExistence(timeout: 3))

        left.press(forDuration: 0.05, thenDragTo: right)
        XCTAssertTrue(app.staticTexts["Deck 1 of 3"].waitForExistence(timeout: 3))

        left.press(forDuration: 0.05, thenDragTo: right)
        XCTAssertTrue(app.staticTexts["Short · expanded"].waitForExistence(timeout: 3))

        // Vertical drag inside the child UIPageViewController still collapses the parent header.
        deckTab.tap()
        XCTAssertTrue(app.staticTexts["Deck · expanded"].waitForExistence(timeout: 3))
        let lower = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
        let upper = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
        lower.press(forDuration: 0.05, thenDragTo: upper)
        XCTAssertTrue(app.staticTexts["Deck · collapsed"].waitForExistence(timeout: 4))
    }
}
