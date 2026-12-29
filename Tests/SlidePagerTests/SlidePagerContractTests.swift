import UIKit
import Testing
@testable import SlidePager

// MARK: - Helpers

/// A page with a table view, primed with scrollable content.
@MainActor
private final class ContractListPage: UIViewController, SlidePagerPage {
    let tableView = UITableView()
    var pageScrollView: UIScrollView? { tableView }

    init(title: String? = nil) {
        super.init(nibName: nil, bundle: nil)
        self.title = title
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        tableView.contentSize = CGSize(width: 390, height: 4000)
    }
}

/// A page that conforms to `SlidePagerPage` but has no scroll view yet.
@MainActor
private final class ContractStaticPage: UIViewController, SlidePagerPage {
    var pageScrollView: UIScrollView? { nil }
}

/// A page whose scroll view is created lazily after it is already current.
@MainActor
private final class LazyScrollPage: UIViewController, SlidePagerPage {
    private var installedTableView: UITableView?
    var pageScrollView: UIScrollView? { installedTableView }

    func installScrollView() -> UITableView {
        let table = UITableView()
        table.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(table)
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.topAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        table.contentSize = CGSize(width: 390, height: 4000)
        installedTableView = table
        return table
    }
}

/// Table view subclass whose `isTracking` can be toggled in headless tests to
/// exercise Invariant 2 (outer pinning while a tracked page is scrolled).
private final class TrackingOverrideTableView: UITableView {
    var forcedTracking = false
    override var isTracking: Bool { forcedTracking || super.isTracking }
}

@MainActor
private final class TrackingOverridePage: UIViewController, SlidePagerPage {
    let tableView = TrackingOverrideTableView()
    var pageScrollView: UIScrollView? { tableView }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        tableView.contentSize = CGSize(width: 390, height: 4000)
    }
}

/// Records every call the container makes to its tab bar.
@MainActor
private final class RecordingTabBar: UIView, SlidePagerTabBar {
    var preferredHeight: CGFloat { 46 }
    var onSelection: ((Int) -> Void)?

    private(set) var reloadCalls: [[String]] = []
    private(set) var selectionCalls: [(index: Int, animated: Bool)] = []
    private(set) var transitionCalls: [(from: Int, to: Int, progress: CGFloat)] = []

    func reloadTabs(titles: [String]) { reloadCalls.append(titles) }
    func setSelectedIndex(_ index: Int, animated: Bool) { selectionCalls.append((index, animated)) }
    func setTransitionProgress(from: Int, to: Int, progress: CGFloat) {
        transitionCalls.append((from, to, progress))
    }
}

/// Custom tab bar with zero height (e.g. hiding tabs for a single-page layout).
@MainActor
private final class ZeroHeightTabBar: UIView, SlidePagerTabBar {
    var preferredHeight: CGFloat { 0 }
    var onSelection: ((Int) -> Void)?
    func reloadTabs(titles: [String]) {}
    func setSelectedIndex(_ index: Int, animated: Bool) {}
}

@MainActor
private final class ContractRecorder: SlidePagerDelegate {
    var selections: [Int] = []
    var reselections: [Int] = []
    var transitions: [Int] = []
    var states: [StickyState] = []

    func slidePager(_ pager: SlidePagerViewController, didSelectTabAt index: Int) {
        selections.append(index)
    }

    func slidePager(_ pager: SlidePagerViewController, didReselectTabAt index: Int) {
        reselections.append(index)
    }

    func slidePager(_ pager: SlidePagerViewController, didTransitionToPageAt index: Int) {
        transitions.append(index)
    }

    func slidePager(_ pager: SlidePagerViewController, didChangeStickyState state: StickyState) {
        states.append(state)
    }
}

// MARK: - Tests

/// The behavior contract documented in the README, verified end to end.
@MainActor
@Suite(.tags(.uiKitHeadless))
struct SlidePagerContractTests {

    private func makePager(
        header: UIView? = UIView(),
        headerHeight: CGFloat? = 200
    ) -> (pager: SlidePagerViewController, tabBar: RecordingTabBar, pages: [ContractListPage]) {
        let tabBar = RecordingTabBar()
        let pages = [
            ContractListPage(title: "Feed"),
            ContractListPage(title: "Grid"),
            ContractListPage(title: "About"),
        ]
        let pager = SlidePagerViewController(
            header: header, headerHeight: headerHeight, tabBar: tabBar, pages: pages
        )
        return (pager, tabBar, pages)
    }

    /// Loads the pager with a concrete size, since unit-test views have no window.
    private func load(_ pager: SlidePagerViewController) {
        pager.loadViewIfNeeded()
        pager.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        pager.view.layoutIfNeeded()
    }

    private func close(_ a: CGFloat, _ b: CGFloat, epsilon: CGFloat = 0.6) -> Bool {
        abs(a - b) <= epsilon
    }

    /// Pumps the main run loop (which drives UIKit animations) until the
    /// condition holds, or the timeout elapses.
    private func waitUntil(
        _ condition: () -> Bool,
        timeout: TimeInterval = 3
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        return condition()
    }

    // MARK: - Tab titles

    @Test("the tab bar receives one title per page on load")
    func reloadTabsReceivesPageTitles() {
        let made = makePager()
        load(made.pager)
        #expect(made.tabBar.reloadCalls == [["Feed", "Grid", "About"]])
    }

    @Test("pages without titles fall back to Tab N")
    func nilTitlesFallBack() {
        let tabBar = RecordingTabBar()
        let pager = SlidePagerViewController(
            header: UIView(), headerHeight: 200, tabBar: tabBar,
            pages: [ContractListPage(), ContractListPage()]
        )
        load(pager)
        #expect(tabBar.reloadCalls == [["Tab 1", "Tab 2"]])
    }

    @Test("the initial settle does not push a selection to the tab bar")
    func initialSelectionIsSilent() {
        let made = makePager()
        load(made.pager)
        #expect(made.pager.selectedIndex == 0)
        #expect(made.tabBar.selectionCalls.isEmpty)
        #expect(made.tabBar.transitionCalls.isEmpty)
    }

    // MARK: - Selection

    @Test("programmatic selection syncs the tab bar and notifies the delegate")
    func programmaticSelectionSyncsTabBar() {
        let made = makePager()
        load(made.pager)
        let recorder = ContractRecorder()
        made.pager.delegate = recorder

        made.pager.selectPage(at: 2, animated: false)

        #expect(made.pager.selectedIndex == 2)
        #expect(made.tabBar.selectionCalls.count == 1)
        #expect(made.tabBar.selectionCalls.first?.index == 2)
        #expect(made.tabBar.selectionCalls.first?.animated == false)
        #expect(recorder.transitions == [2])
        #expect(recorder.selections.isEmpty, "a programmatic change is not a tab tap")
    }

    @Test("out-of-range selection is ignored", arguments: [-1, 3, 99])
    func invalidSelectionIgnored(index: Int) {
        let made = makePager()
        load(made.pager)
        let recorder = ContractRecorder()
        made.pager.delegate = recorder

        made.pager.selectPage(at: index, animated: false)

        #expect(made.pager.selectedIndex == 0)
        #expect(recorder.transitions.isEmpty)
    }

    @Test("a tab tap reports the selection and settles the new page")
    func tabTapFlow() {
        let made = makePager()
        load(made.pager)
        let recorder = ContractRecorder()
        made.pager.delegate = recorder

        made.tabBar.onSelection?(1)

        #expect(recorder.selections == [1])
        #expect(waitUntil { made.pager.selectedIndex == 1 }, "the animated transition should settle")
        #expect(recorder.transitions == [1])
        #expect(made.tabBar.selectionCalls.count == 1)
        #expect(made.tabBar.selectionCalls.first?.index == 1)
        #expect(made.tabBar.selectionCalls.first?.animated == true)
    }

    @Test("animated programmatic selection settles even without animations")
    func animatedProgrammaticSelectWithoutAnimations() {
        let made = makePager()
        load(made.pager)
        let recorder = ContractRecorder()
        made.pager.delegate = recorder

        UIView.performWithoutAnimation {
            made.pager.selectPage(at: 2, animated: true)
        }

        #expect(waitUntil { made.pager.selectedIndex == 2 }, "completion handler should still settle")
        #expect(recorder.transitions == [2])
        #expect(made.tabBar.selectionCalls.last?.index == 2)
        #expect(made.tabBar.selectionCalls.last?.animated == true)
    }

    @Test("animated programmatic selection settles even before layout gives the pager a width")
    func animatedProgrammaticSelectAtZeroWidth() {
        let made = makePager()
        made.pager.loadViewIfNeeded()
        // Width is still 0, so pagingScrollView KVO exits early; settlement must
        // come from setViewControllers' completion handler.
        let recorder = ContractRecorder()
        made.pager.delegate = recorder

        made.pager.selectPage(at: 2, animated: true)

        #expect(waitUntil { made.pager.selectedIndex == 2 }, "completion handler should settle at zero width")
        #expect(recorder.transitions == [2])
        #expect(made.tabBar.selectionCalls.last?.index == 2)
        #expect(made.tabBar.selectionCalls.last?.animated == true)
    }

    @Test("rapid animated tab taps settle on the final selection")
    func rapidAnimatedTabTaps() {
        let made = makePager()
        load(made.pager)
        let recorder = ContractRecorder()
        made.pager.delegate = recorder

        made.tabBar.onSelection?(1)
        made.tabBar.onSelection?(2)

        #expect(recorder.selections == [1, 2])
        #expect(waitUntil { made.pager.selectedIndex == 2 }, "final tap should settle")
        #expect(recorder.transitions.last == 2)
        #expect(made.tabBar.selectionCalls.last?.index == 2)
        #expect(made.tabBar.selectionCalls.last?.animated == true)
    }

    @Test("pre-load selectedIndex syncs the tab bar on load")
    func preLoadSelectedIndexSyncsTabBar() {
        let bar = UnderlineTabBarView(titles: ["Feed", "Grid", "About"])
        let pager = SlidePagerViewController(
            header: UIView(),
            headerHeight: 200,
            tabBar: bar,
            pages: [
                ContractListPage(title: "Feed"),
                ContractListPage(title: "Grid"),
                ContractListPage(title: "About"),
            ]
        )
        pager.selectedIndex = 2
        load(pager)

        #expect(pager.selectedIndex == 2)
        #expect(bar.selectedIndex == 2)
        #expect(bar.buttons[2].isSelected)
        #expect(!bar.buttons[0].isSelected)
    }

    @Test("updating pages while preserving the current page resyncs the tab bar")
    func updatingPagesResyncsTabBar() {
        let made = makePager()
        load(made.pager)
        made.pager.selectPage(at: 1, animated: false)

        let recorder = ContractRecorder()
        made.pager.delegate = recorder
        let beforeCalls = made.tabBar.selectionCalls.count

        made.pager.pages = made.pages + [ContractListPage(title: "Extra")]

        #expect(made.pager.selectedIndex == 1)
        #expect(made.tabBar.selectionCalls.count == beforeCalls + 1)
        #expect(made.tabBar.selectionCalls.last?.index == 1)
        #expect(recorder.transitions.isEmpty, "same displayed page should not fire a transition")
    }

    @Test("tapping the visible tab does nothing")
    func sameTabTapIsNoOp() {
        let made = makePager()
        load(made.pager)
        let recorder = ContractRecorder()
        made.pager.delegate = recorder

        made.tabBar.onSelection?(0)

        #expect(recorder.selections.isEmpty)
        #expect(recorder.transitions.isEmpty)
        #expect(made.pager.selectedIndex == 0)
    }

    // MARK: - Scroll state across page switches

    @Test("a collapsed pager preserves each page's scroll offset across tab switches")
    func pageOffsetsSurviveTabSwitches() {
        let made = makePager()
        load(made.pager)
        let recorder = ContractRecorder()
        made.pager.delegate = recorder

        made.pager.outerScrollView.setContentOffset(CGPoint(x: 0, y: 200), animated: false)
        #expect(made.pager.stickyState == .collapsed)

        // Pre-scroll page 1 before it is ever shown.
        let grid = made.pages[1]
        grid.loadViewIfNeeded()
        grid.tableView.contentOffset = CGPoint(x: 0, y: 120)

        made.pager.selectPage(at: 1, animated: false)
        #expect(close(grid.tableView.contentOffset.y, 120))
        made.pager.selectPage(at: 0, animated: false)
        #expect(close(grid.tableView.contentOffset.y, 120), "offset must survive while collapsed")
        made.pager.selectPage(at: 1, animated: false)
        #expect(close(grid.tableView.contentOffset.y, 120))

        // The header itself never moved.
        #expect(close(made.pager.outerScrollView.contentOffset.y, 200))
        #expect(recorder.transitions == [1, 0, 1])
    }

    @Test("an expanded pager pins the incoming page to its top")
    func incomingPageSyncsToCollapse() {
        let made = makePager()
        load(made.pager)

        let grid = made.pages[1]
        grid.loadViewIfNeeded()
        grid.tableView.contentOffset = CGPoint(x: 0, y: 80)

        made.pager.selectPage(at: 1, animated: false)

        #expect(close(grid.tableView.contentOffset.y, 0), "incoming page syncs to the collapse amount")
        #expect(close(made.pager.outerScrollView.contentOffset.y, 0), "a page switch must not move the header")
    }

    // MARK: - Sticky state reporting

    @Test("partial collapse reports one continuous progress state")
    func partialCollapseStates() {
        let made = makePager()
        load(made.pager)
        let recorder = ContractRecorder()
        made.pager.delegate = recorder

        made.pager.outerScrollView.setContentOffset(CGPoint(x: 0, y: 100), animated: false)

        #expect(made.pager.stickyState == .partiallyCollapsed(progress: 0.5))
        #expect(recorder.states == [.partiallyCollapsed(progress: 0.5)])
    }

    @Test("a partly collapsed header does not snap after layout")
    func partialStaysAfterLayout() {
        let made = makePager()
        load(made.pager)
        made.pager.outerScrollView.setContentOffset(CGPoint(x: 0, y: 100), animated: false)

        made.pager.view.setNeedsLayout()
        made.pager.view.layoutIfNeeded()

        #expect(close(made.pager.outerScrollView.contentOffset.y, 100))
        #expect(made.pager.stickyState == .partiallyCollapsed(progress: 0.5))
    }

    // MARK: - Header height changes

    @Test("a partially collapsed header keeps its collapse when the header resizes")
    func headerResizePreservesPartialCollapse() {
        let made = makePager()
        load(made.pager)
        made.pager.outerScrollView.setContentOffset(CGPoint(x: 0, y: 100), animated: false)

        // Growing keeps the absolute collapse distance.
        made.pager.updateHeaderHeight(150, animated: false)
        #expect(made.pager.currentHeaderHeight == 150)
        #expect(close(made.pager.outerScrollView.contentOffset.y, 100))
        #expect(made.pager.stickyState == .partiallyCollapsed(progress: 100.0 / 150.0))

        // Shrinking past the current collapse clamps to fully collapsed.
        made.pager.updateHeaderHeight(80, animated: false)
        #expect(made.pager.currentHeaderHeight == 80)
        #expect(close(made.pager.outerScrollView.contentOffset.y, 80))
        #expect(made.pager.stickyState == .collapsed)
    }

    @Test("a nil height is derived from the header fitting size")
    func fittingSizeHeader() throws {
        let header = UIView()
        header.heightAnchor.constraint(equalToConstant: 123).isActive = true
        let tabBar = RecordingTabBar()
        let pager = SlidePagerViewController(
            header: header, headerHeight: nil, tabBar: tabBar, pages: [ContractListPage()]
        )
        load(pager)

        #expect(pager.currentHeaderHeight == 123)
        let installedHeader = try #require(pager.headerView)
        #expect(installedHeader === header)
    }

    @Test("updateHeaderHeight(nil) re-derives the fitting size")
    func rederiveAfterExplicit() {
        let header = UIView()
        header.heightAnchor.constraint(equalToConstant: 123).isActive = true
        let tabBar = RecordingTabBar()
        let pager = SlidePagerViewController(
            header: header, headerHeight: 200, tabBar: tabBar, pages: [ContractListPage()]
        )
        load(pager)
        #expect(pager.currentHeaderHeight == 200)

        pager.updateHeaderHeight(nil, animated: false)
        #expect(pager.currentHeaderHeight == 123)
    }

    // MARK: - Safe area

    /// A host that reports a fixed 100pt top safe-area inset, so the pager's
    /// safe-area layout can be exercised without a real scene.
    private final class FixedInsetHostView: UIView {
        override var safeAreaInsets: UIEdgeInsets {
            UIEdgeInsets(top: 100, left: 0, bottom: 0, right: 0)
        }
    }

    @Test("the header starts below the top safe-area inset")
    func safeAreaInsetLaysOutBelowTopInset() throws {
        let made = makePager()
        load(made.pager)

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let host = FixedInsetHostView(frame: window.bounds)
        window.addSubview(host)
        made.pager.view.frame = host.bounds
        made.pager.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(made.pager.view)

        // Safe-area propagation itself triggers another layout pass
        // (viewSafeAreaInsetsDidChange), so pump a few cycles.
        for _ in 0..<3 {
            window.setNeedsLayout()
            window.layoutIfNeeded()
        }

        let header = try #require(made.pager.headerView)
        let container = try #require(header.superview)
        try #require(
            made.pager.view.safeAreaInsets.top == 100,
            "the host's insets must reach the pager's view"
        )
        let frameInOuter = made.pager.outerScrollView.convert(header.frame, from: container)
        #expect(close(frameInOuter.minY, 100))

        // The sticky stop is still the header height itself.
        made.pager.outerScrollView.setContentOffset(CGPoint(x: 0, y: 200), animated: false)
        #expect(made.pager.stickyState == .collapsed)

        made.pager.view.removeFromSuperview()
    }

    // MARK: - Pages without scroll views

    @Test("pages without a scroll view still collapse the header")
    func plainPagesCollapse() {
        let tabBar = RecordingTabBar()
        let pager = SlidePagerViewController(
            tabBar: tabBar,
            pages: [ContractStaticPage(), UIViewController()]
        )
        load(pager)
        #expect(pager.currentHeaderHeight == 0)
        #expect(pager.stickyState == .collapsed)

        pager.outerScrollView.setContentOffset(CGPoint(x: 0, y: 100), animated: false)
        #expect(pager.stickyState == .collapsed)
    }

    // MARK: - Removing header & headerless coordination

    @Test("removing headerView clears explicit header height and pins immediately")
    func removingHeaderClearsExplicitHeight() {
        let made = makePager(header: UIView(), headerHeight: 200)
        load(made.pager)
        #expect(made.pager.currentHeaderHeight == 200)
        #expect(made.pager.stickyState == .expanded)

        made.pager.headerView = nil
        made.pager.view.layoutIfNeeded()

        #expect(made.pager.headerView == nil)
        #expect(made.pager.currentHeaderHeight == 0)
        #expect(made.pager.stickyState == .collapsed)
        #expect(close(made.pager.outerScrollView.contentOffset.y, 0))
    }

    @Test("initializing with nil header and explicit height still resolves to zero")
    func nilHeaderWithExplicitHeightResolvesToZero() {
        let made = makePager(header: nil, headerHeight: 200)
        load(made.pager)

        #expect(made.pager.currentHeaderHeight == 0)
        #expect(made.pager.stickyState == .collapsed)
    }

    @Test("a headerless pager leaves vertical pans and bounce to the scrollable page")
    func headerlessPagerLeavesVerticalPanToPage() {
        let made = makePager(header: nil, headerHeight: nil)
        load(made.pager)
        let page = made.pages[0]

        #expect(page.tableView.gestureRecognizerShouldBegin(page.tableView.panGestureRecognizer))
        #expect(made.pager.outerScrollView.allowsVerticalPan?(CGPoint(x: 0, y: 40)) == false)
        #expect(made.pager.outerScrollView.allowsVerticalPan?(CGPoint(x: 0, y: -40)) == false)
    }

    @Test("a collapsed non-scrolling page lets the outer scroll view bounce vertically")
    func collapsedShortPageAllowsOuterBounce() {
        let made = makePager(header: UIView(), headerHeight: 200)
        load(made.pager)
        let page = made.pages[0]
        page.tableView.contentSize = CGSize(width: 390, height: 100)
        made.pager.outerScrollView.setContentOffset(CGPoint(x: 0, y: 200), animated: false)

        #expect(made.pager.stickyState == .collapsed)
        #expect(made.pager.outerScrollView.allowsVerticalPan?(CGPoint(x: 0, y: -40)) == true)
    }

    @Test("a cancelled horizontal swipe clears tab bar transition tracking")
    func cancelledSwipeClearsTabBarTracking() throws {
        let bar = UnderlineTabBarView(titles: ["Feed", "Grid", "About"])
        let pages = [
            ContractListPage(title: "Feed"),
            ContractListPage(title: "Grid"),
            ContractListPage(title: "About"),
        ]
        let pager = SlidePagerViewController(
            header: UIView(), headerHeight: 200, tabBar: bar, pages: pages
        )
        load(pager)

        let pageController = try #require(pager.children.compactMap { $0 as? UIPageViewController }.first)
        // Simulate an interactive swipe that moved 30% toward tab 1 and cancelled back to tab 0.
        bar.setTransitionProgress(from: 0, to: 1, progress: 0.3)
        pager.pageViewController(
            pageController,
            didFinishAnimating: true,
            previousViewControllers: [pages[0]],
            transitionCompleted: false
        )

        // If tracking state was cleared, changing distribution repositions the underline cleanly.
        bar.distribution = .fillEqually
        bar.layoutIfNeeded()
        let firstButtonMidX = bar.buttons[0].convert(CGPoint(x: bar.buttons[0].bounds.midX, y: 0), to: bar).x
        let underline = try #require(findUnderline(in: bar))
        #expect(close(underline.frame.midX, firstButtonMidX, epsilon: 1.0))
    }

    private func findUnderline(in view: UIView) -> UIView? {
        if abs(view.bounds.height - 3) < 0.5, view.bounds.width > 0, !(view is UIScrollView) {
            return view
        }
        for subview in view.subviews {
            if let found = findUnderline(in: subview) { return found }
        }
        return nil
    }

    // MARK: - Coasting, invariants, lazy pages, policy cleanup, scrollsToTop

    @Test("programmatic sticky and header mutations stop active coasting")
    func programmaticMutationsStopCoasting() {
        let made = makePager()
        load(made.pager)

        made.pager.startCoast(fingerVelocity: -500)
        #expect(made.pager.isCoasting)
        made.pager.stickyState = .collapsed
        #expect(!made.pager.isCoasting)

        made.pager.startCoast(fingerVelocity: 500)
        #expect(made.pager.isCoasting)
        made.pager.updateHeaderHeight(140, animated: false)
        #expect(!made.pager.isCoasting)

        made.pager.startCoast(fingerVelocity: 500)
        #expect(made.pager.isCoasting)
        made.pager.headerView = UIView()
        #expect(!made.pager.isCoasting)
    }

    @Test("an interactive horizontal swipe stops coasting and restores page bounces")
    func interactiveSwipeRestoresBouncesAndStopsCoast() throws {
        let made = makePager()
        load(made.pager)
        let page = made.pages[0]
        #expect(page.tableView.bounces)

        made.pager.suspendPageBounces()
        made.pager.startCoast(fingerVelocity: -500)
        #expect(!page.tableView.bounces)
        #expect(made.pager.isCoasting)

        let pageController = try #require(made.pager.children.compactMap { $0 as? UIPageViewController }.first)
        made.pager.pageViewController(pageController, willTransitionTo: [made.pages[1]])

        #expect(!made.pager.isCoasting)
        #expect(page.tableView.bounces)
    }

    @Test("a lazily created pageScrollView is observed and synced without switching pages")
    func lazyPageScrollViewIsObservedAndSynced() {
        let lazyPage = LazyScrollPage()
        lazyPage.title = "Lazy"
        let pager = SlidePagerViewController(
            header: UIView(),
            headerHeight: 200,
            tabBar: UnderlineTabBarView(titles: ["Lazy"]),
            pages: [lazyPage]
        )
        load(pager)
        #expect(pager.outerScrollView.scrollsToTop)

        pager.stickyState = .collapsed
        let table = lazyPage.installScrollView()
        table.contentOffset = CGPoint(x: 0, y: 200)

        pager.stickyState = .expanded

        #expect(pager.stickyState == .expanded)
        #expect(close(pager.outerScrollView.contentOffset.y, 0))
        #expect(close(table.contentOffset.y, 0))
        #expect(!pager.outerScrollView.scrollsToTop)
    }

    @Test("invariant 2 pinning outerScrollView reports collapsed stickyState immediately")
    func invariant2UpdatesStickyStateImmediately() {
        let page = TrackingOverridePage()
        page.title = "Tracked"
        let pager = SlidePagerViewController(
            header: UIView(),
            headerHeight: 200,
            tabBar: RecordingTabBar(),
            pages: [page]
        )
        load(pager)
        let recorder = ContractRecorder()
        pager.delegate = recorder

        pager.stickyState = .collapsed
        page.tableView.contentOffset = CGPoint(x: 0, y: 120)
        page.tableView.forcedTracking = true

        // Pull outerScrollView below sticky while the page is actively tracked
        // below its top; Invariant 2 must pin outer back to 200 and keep state collapsed.
        pager.outerScrollView.setContentOffset(CGPoint(x: 0, y: 100), animated: false)

        #expect(close(pager.outerScrollView.contentOffset.y, 200))
        #expect(pager.stickyState == .collapsed)
        #expect(recorder.states.last == .collapsed)
    }

    @Test("replacing pages clears the pan policy from removed pages")
    func replacingPagesClearsRemovedPagePolicy() {
        let made = makePager()
        load(made.pager)
        let removedPage = made.pages[0]
        #expect(!removedPage.tableView.gestureRecognizerShouldBegin(removedPage.tableView.panGestureRecognizer))

        made.pager.pages = [ContractListPage(title: "Fresh")]

        #expect(removedPage.tableView.gestureRecognizerShouldBegin(removedPage.tableView.panGestureRecognizer))
    }

    @Test("only one visible scroll view enables scrollsToTop at a time")
    func scrollsToTopCoordination() throws {
        let bar = UnderlineTabBarView(titles: ["List", "Static"])
        let listPage = ContractListPage(title: "List")
        let staticPage = ContractStaticPage()
        staticPage.title = "Static"
        let pager = SlidePagerViewController(
            header: UIView(),
            headerHeight: 200,
            tabBar: bar,
            pages: [listPage, staticPage]
        )
        load(pager)

        let pageController = try #require(pager.children.compactMap { $0 as? UIPageViewController }.first)
        let pagingScroll = try #require(pageController.view.subviews.compactMap { $0 as? UIScrollView }.first)
        let tabScroll = try #require(bar.subviews.compactMap { $0 as? UIScrollView }.first)

        // Scrollable page: only the page's tableView has scrollsToTop enabled.
        #expect(!pager.outerScrollView.scrollsToTop)
        #expect(!pagingScroll.scrollsToTop)
        #expect(!tabScroll.scrollsToTop)
        #expect(listPage.tableView.scrollsToTop)

        // Static page: outerScrollView takes scrollsToTop so status-bar tap expands the header.
        pager.selectPage(at: 1, animated: false)
        #expect(pager.outerScrollView.scrollsToTop)
        #expect(!pagingScroll.scrollsToTop)
        #expect(!tabScroll.scrollsToTop)

        // Back to scrollable page: outerScrollView yields scrollsToTop again.
        pager.selectPage(at: 0, animated: false)
        #expect(!pager.outerScrollView.scrollsToTop)
    }

    @Test("swapping tabBarView clears onSelection on the replaced bar")
    func swappingTabBarClearsOldSelectionCallback() {
        let made = makePager()
        load(made.pager)
        let oldBar = made.tabBar
        #expect(oldBar.onSelection != nil)

        let replacement = RecordingTabBar()
        made.pager.tabBarView = replacement

        #expect(oldBar.onSelection == nil)
        #expect(replacement.onSelection != nil)
    }

    @Test("a zero-height custom tab bar reserves zero height cleanly")
    func zeroHeightTabBarSupported() {
        let bar = ZeroHeightTabBar()
        let pager = SlidePagerViewController(
            header: UIView(),
            headerHeight: 200,
            tabBar: bar,
            pages: [ContractListPage(title: "Only")]
        )
        load(pager)

        #expect(close(bar.bounds.height, 0))
        #expect(close(pager.outerScrollView.contentSize.height, pager.view.bounds.height + 200))
    }

    @Test("animated updateHeaderHeight updates outerScrollView contentSize in sync")
    func animatedHeaderHeightUpdatesOuterContentSize() {
        let made = makePager(header: UIView(), headerHeight: 200)
        load(made.pager)
        made.pager.stickyState = .collapsed

        made.pager.updateHeaderHeight(120, animated: true)

        #expect(made.pager.currentHeaderHeight == 120)
        #expect(made.pager.stickyState == .collapsed)
        #expect(close(made.pager.outerScrollView.contentOffset.y, 120))
        #expect(close(made.pager.outerScrollView.contentSize.height, made.pager.view.bounds.height + 120))
    }

    @Test("a layout pass at progress 1.0 before settle does not snap the underline back to the old tab")
    func layoutAtFullProgressDoesNotSnapBack() throws {
        let bar = UnderlineTabBarView(titles: ["List", "Grid", "Short", "List 2"])
        let pager = SlidePagerViewController(
            header: UIView(),
            headerHeight: 200,
            tabBar: bar,
            pages: [
                ContractListPage(title: "List"),
                ContractListPage(title: "Grid"),
                ContractStaticPage(),
                ContractListPage(title: "List 2"),
            ]
        )
        load(pager)

        let underline = try #require(findUnderline(in: bar))
        bar.setTransitionProgress(from: 0, to: 1, progress: 1.0)
        let targetMidX = underline.frame.midX

        // Layout triggered while the incoming page mounts (before setSelectedIndex)
        // must leave the underline on the incoming tab, not snap back to tab 0.
        bar.setNeedsLayout()
        bar.layoutIfNeeded()
        #expect(close(underline.frame.midX, targetMidX, epsilon: 0.5))

        // Settling via didFinishAnimating clears transition tracking and keeps it centered.
        let pvc = try #require(pager.children.compactMap { $0 as? UIPageViewController }.first)
        pvc.setViewControllers([pager.pages[1]], direction: .forward, animated: false)
        pager.pageViewController(
            pvc,
            didFinishAnimating: true,
            previousViewControllers: [pager.pages[0]],
            transitionCompleted: true
        )
        #expect(bar.selectedIndex == 1)
        #expect(close(underline.frame.midX, targetMidX, epsilon: 0.5))
    }

    // MARK: - Public scrollView & UIRefreshControl

    @Test("public scrollView exposes the outer scroll view and accepts a UIRefreshControl")
    func publicScrollViewSupportsRefreshControl() {
        let made = makePager()
        load(made.pager)

        let refreshControl = UIRefreshControl()
        made.pager.scrollView.refreshControl = refreshControl

        #expect(made.pager.scrollView === made.pager.outerScrollView)
        #expect(made.pager.scrollView.refreshControl === refreshControl)
    }

    @Test("a headerless pager with a parent refreshControl allows pull-down at top")
    func headerlessPagerWithParentRefreshControlAllowsPullDown() {
        let made = makePager(header: nil, headerHeight: nil)
        load(made.pager)
        let page = made.pages[0]

        // Without a parent refreshControl, headerless pager yields all vertical pans to the page.
        #expect(made.pager.outerScrollView.allowsVerticalPan?(CGPoint(x: 0, y: 40)) == false)

        // With a parent refreshControl attached, pulling down at page top routes to the outer scrollView.
        made.pager.scrollView.refreshControl = UIRefreshControl()
        #expect(made.pager.outerScrollView.allowsVerticalPan?(CGPoint(x: 0, y: 40)) == true)
        #expect(made.pager.outerScrollView.allowsVerticalPan?(CGPoint(x: 0, y: -40)) == false)

        // Once the page itself is scrolled down, pulling down stays with the page.
        page.tableView.contentOffset = CGPoint(x: 0, y: 80)
        #expect(made.pager.outerScrollView.allowsVerticalPan?(CGPoint(x: 0, y: 40)) == false)
    }

    @Test("expanded stickyState and header resizes preserve an active top inset")
    func activeTopInsetPreservedOnExpandedAndHeaderResize() {
        let made = makePager(header: UIView(), headerHeight: 200)
        load(made.pager)

        // Simulate an active refreshControl top inset (-60 resting offset).
        made.pager.scrollView.contentInset.top = 60
        made.pager.stickyState = .expanded
        #expect(close(made.pager.scrollView.contentOffset.y, -60))
        #expect(made.pager.stickyState == .expanded)

        // Changing header height while expanded keeps the -60 refresh offset intact.
        made.pager.updateHeaderHeight(140, animated: false)
        #expect(close(made.pager.scrollView.contentOffset.y, -60))
    }

    // MARK: - Animated stickyState & empty pages

    @Test("setStickyState supports immediate and animated transitions including pre-load")
    func setStickyStateAnimatedAndPreLoad() {
        let made = makePager(header: UIView(), headerHeight: 200)
        made.pager.setStickyState(.partiallyCollapsed(progress: 0.5), animated: false)
        load(made.pager)

        #expect(close(made.pager.scrollView.contentOffset.y, 100))

        made.pager.setStickyState(.collapsed, animated: false)
        #expect(close(made.pager.scrollView.contentOffset.y, 200))
        #expect(made.pager.stickyState == .collapsed)

        made.pager.setStickyState(.expanded, animated: true)
        #expect(close(made.pager.scrollView.contentOffset.y, 0))
        #expect(made.pager.stickyState == .expanded)
    }

    @Test("assigning empty pages clears tabs cleanly and recovers when new pages arrive")
    func emptyPagesLifecycle() {
        let made = makePager(header: UIView(), headerHeight: 200)
        load(made.pager)
        #expect(made.tabBar.reloadCalls.last == ["Feed", "Grid", "About"])

        made.pager.pages = []
        #expect(made.pager.pages.isEmpty)
        #expect(made.tabBar.reloadCalls.last == [])
        #expect(made.pager.outerScrollView.scrollsToTop)

        let replacement = [
            ContractListPage(title: "Alpha"),
            ContractListPage(title: "Beta"),
        ]
        made.pager.pages = replacement
        #expect(made.pager.pages.count == 2)
        #expect(made.tabBar.reloadCalls.last == ["Alpha", "Beta"])
        #expect(made.pager.selectedIndex == 0)
        #expect(!made.pager.outerScrollView.scrollsToTop)
    }

    @Test("initializing with empty pages loads cleanly")
    func initWithEmptyPagesLoadsCleanly() {
        let tabBar = RecordingTabBar()
        let pager = SlidePagerViewController(header: UIView(), headerHeight: 150, tabBar: tabBar, pages: [])
        load(pager)

        #expect(pager.pages.isEmpty)
        #expect(tabBar.reloadCalls.last == [])
    }

    // MARK: - Section 1: Active-tab re-tap, scrollToTop, reloadTabTitles, isPagingEnabled

    @Test("re-tapping the active tab fires didReselectTabAt and optionally scrolls to top")
    func activeTabRetapReselectsAndScrollsToTop() {
        let made = makePager(header: UIView(), headerHeight: 200)
        load(made.pager)
        let recorder = ContractRecorder()
        made.pager.delegate = recorder

        made.pager.stickyState = .collapsed
        made.pages[0].tableView.setContentOffset(CGPoint(x: 0, y: 320), animated: false)

        // Default scrollsToTopOnActiveTabTap == true resets page and header.
        made.tabBar.onSelection?(0)
        #expect(recorder.selections.isEmpty)
        #expect(recorder.reselections == [0])
        #expect(close(made.pages[0].tableView.contentOffset.y, 0))
        #expect(close(made.pager.scrollView.contentOffset.y, 0))
        #expect(made.pager.stickyState == .expanded)

        // When scrollsToTopOnActiveTabTap == false, delegate fires without scrolling.
        made.pager.scrollsToTopOnActiveTabTap = false
        made.pager.stickyState = .collapsed
        made.pages[0].tableView.setContentOffset(CGPoint(x: 0, y: 240), animated: false)

        made.tabBar.onSelection?(0)
        #expect(recorder.reselections == [0, 0])
        #expect(close(made.pages[0].tableView.contentOffset.y, 240))
        #expect(made.pager.stickyState == .collapsed)
    }

    @Test("scrollToTop resets active page and header while preserving active refresh inset")
    func scrollToTopPreservesRefreshInset() {
        let made = makePager(header: UIView(), headerHeight: 200)
        load(made.pager)

        made.pager.scrollView.contentInset.top = 60
        made.pager.stickyState = .collapsed
        made.pages[0].tableView.setContentOffset(CGPoint(x: 0, y: 400), animated: false)

        made.pager.scrollToTop(animated: false)
        #expect(close(made.pages[0].tableView.contentOffset.y, 0))
        #expect(close(made.pager.scrollView.contentOffset.y, -60))
        #expect(made.pager.stickyState == .expanded)
    }

    @Test("reloadTabTitles refreshes tab bar labels without resetting selection or page scroll")
    func reloadTabTitlesPreservesState() {
        let made = makePager(header: UIView(), headerHeight: 200)
        load(made.pager)

        made.pager.selectPage(at: 1, animated: false)
        made.pager.stickyState = .collapsed
        made.pages[1].tableView.setContentOffset(CGPoint(x: 0, y: 180), animated: false)

        made.pages[1].title = "Grid (42)"
        made.pager.reloadTabTitles()

        #expect(made.tabBar.reloadCalls.last == ["Feed", "Grid (42)", "About"])
        #expect(made.pager.selectedIndex == 1)
        #expect(close(made.pages[1].tableView.contentOffset.y, 180))
    }

    @Test("isPagingEnabled toggles horizontal paging scroll while preserving programmatic selection")
    func isPagingEnabledTogglesSwipeScrolling() throws {
        let made = makePager()
        made.pager.isPagingEnabled = false
        load(made.pager)

        func findScrollViews(in root: UIView) -> [UIScrollView] {
            var found: [UIScrollView] = []
            if let sv = root as? UIScrollView { found.append(sv) }
            for subview in root.subviews { found.append(contentsOf: findScrollViews(in: subview)) }
            return found
        }
        let paging = try #require(
            findScrollViews(in: made.pager.view).first {
                $0 !== made.pager.outerScrollView && !($0 is UITableView)
            }
        )
        #expect(!paging.isScrollEnabled)

        // Programmatic selection still works when swipe paging is disabled.
        made.pager.selectPage(at: 2, animated: false)
        #expect(made.pager.selectedIndex == 2)

        made.pager.isPagingEnabled = true
        #expect(paging.isScrollEnabled)
    }

    // MARK: - Section 2: minimumHeaderHeight, stretchesHeaderOnPullDown, headerSnapBehavior

    @Test("minimumHeaderHeight keeps a pinned strip and reduces collapsible range")
    func minimumHeaderHeightReducesCollapsibleRange() {
        let made = makePager(header: UIView(), headerHeight: 200)
        made.pager.minimumHeaderHeight = 60
        load(made.pager)

        // Max outer offset is 200 - 60 = 140.
        made.pager.stickyState = .collapsed
        #expect(close(made.pager.scrollView.contentOffset.y, 140))
        #expect(made.pager.stickyState == .collapsed)
        #expect(close(made.pager.scrollView.contentSize.height, made.pager.view.bounds.height + 140))

        // Updating minimumHeaderHeight while collapsed keeps the pinned state at the new max.
        made.pager.minimumHeaderHeight = 80
        #expect(close(made.pager.scrollView.contentOffset.y, 120))
        #expect(made.pager.stickyState == .collapsed)
    }

    @Test("stretchesHeaderOnPullDown extends the header upward during top overscroll")
    func stretchyHeaderExtendsOnOverscroll() {
        let header = UIView()
        let made = makePager(header: header, headerHeight: 200)
        made.pager.stretchesHeaderOnPullDown = true
        load(made.pager)

        let restingHeight = header.frame.height
        #expect(close(restingHeight, 200))

        // Pull 50pt past the top resting offset.
        made.pager.scrollView.setContentOffset(CGPoint(x: 0, y: -50), animated: false)
        made.pager.view.layoutIfNeeded()
        #expect(close(header.frame.height, 250))

        // Disabling resets back to the normal height.
        made.pager.stretchesHeaderOnPullDown = false
        made.pager.view.layoutIfNeeded()
        #expect(close(header.frame.height, 200))
    }

    @Test("headerSnapBehavior snaps partially collapsed headers when dragging finishes")
    func headerSnapBehaviorSnapsOnDragEnd() {
        let made = makePager(header: UIView(), headerHeight: 200)
        made.pager.headerSnapBehavior = .nearest(threshold: 0.5)
        load(made.pager)

        // Release at 70% collapsed -> snaps to .collapsed (200).
        made.pager.scrollView.setContentOffset(CGPoint(x: 0, y: 140), animated: false)
        made.pager.scrollViewDidEndDragging(made.pager.scrollView, willDecelerate: false)
        #expect(close(made.pager.scrollView.contentOffset.y, 200))
        #expect(made.pager.stickyState == .collapsed)

        // Release at 25% collapsed -> snaps to .expanded (0).
        made.pager.scrollView.setContentOffset(CGPoint(x: 0, y: 50), animated: false)
        made.pager.scrollViewDidEndDecelerating(made.pager.scrollView)
        #expect(close(made.pager.scrollView.contentOffset.y, 0))
        #expect(made.pager.stickyState == .expanded)

        // With .none (default), partial release does not snap.
        made.pager.headerSnapBehavior = .none
        made.pager.scrollView.setContentOffset(CGPoint(x: 0, y: 110), animated: false)
        made.pager.scrollViewDidEndDragging(made.pager.scrollView, willDecelerate: false)
        #expect(close(made.pager.scrollView.contentOffset.y, 110))
    }

    // MARK: - Nested horizontal scroll views

    @Test("nested horizontal scroll views take priority mid-carousel and yield at edges when adjacent pages exist")
    func nestedHorizontalCarouselPolicy() throws {
        final class CarouselPage: UIViewController, SlidePagerPage {
            let verticalScroll = UIScrollView()
            let carousel = UIScrollView()
            var pageScrollView: UIScrollView? { verticalScroll }

            override func viewDidLoad() {
                super.viewDidLoad()
                verticalScroll.frame = CGRect(x: 0, y: 0, width: 390, height: 800)
                verticalScroll.contentSize = CGSize(width: 390, height: 2000)
                view.addSubview(verticalScroll)

                carousel.frame = CGRect(x: 0, y: 0, width: 390, height: 100)
                carousel.contentSize = CGSize(width: 1000, height: 100)
                verticalScroll.addSubview(carousel)
            }
        }

        final class StubVelocityPan: UIPanGestureRecognizer {
            var stubVelocity: CGPoint = .zero
            var stubLocation: CGPoint = .zero
            override func velocity(in view: UIView?) -> CGPoint { stubVelocity }
            override func location(in view: UIView?) -> CGPoint { stubLocation }
        }

        let first = CarouselPage()
        first.title = "First"
        let middle = CarouselPage()
        middle.title = "Middle"
        let last = CarouselPage()
        last.title = "Last"

        let pager = SlidePagerViewController(
            header: UIView(),
            headerHeight: 160,
            tabBar: RecordingTabBar(),
            pages: [first, middle, last]
        )
        load(pager)
        pager.selectPage(at: 1, animated: false)
        pager.view.layoutIfNeeded()

        func findScrollViews(in root: UIView) -> [UIScrollView] {
            var found: [UIScrollView] = []
            if let sv = root as? UIScrollView { found.append(sv) }
            for subview in root.subviews { found.append(contentsOf: findScrollViews(in: subview)) }
            return found
        }
        let paging = try #require(
            findScrollViews(in: pager.view).first {
                $0 !== pager.outerScrollView && $0 !== middle.verticalScroll && $0 !== middle.carousel
            }
        )

        // Hit-testing inside the carousel discovers it as the nested horizontal scroll view.
        let pointInPaging = middle.carousel.convert(CGPoint(x: 50, y: 50), to: paging)
        let found = PageTransitionCoordinator.nestedHorizontalScrollView(at: pointInPaging, in: paging)
        #expect(found === middle.carousel)

        // Mid-carousel: nested carousel owns horizontal pans (both left and right).
        middle.carousel.contentOffset = CGPoint(x: 150, y: 0)
        #expect(middle.carousel.gestureRecognizerShouldBegin(middle.carousel.panGestureRecognizer) == true)

        // Simulate horizontal swipe at left edge on middle page (previous page exists):
        // paging's pan policy yields while mid-carousel and allows when at edge.
        let pan = StubVelocityPan()
        pan.stubLocation = pointInPaging
        pan.stubVelocity = CGPoint(x: 200, y: 0)
        // Verify via ScrollRules + live carousel metrics on middle page.
        let midCtx = ScrollViewMetrics.horizontalContext(of: middle.carousel)
        #expect(ScrollRules.nestedHorizontalShouldConsume(
            dx: 200, nested: midCtx, canPageDraggingLeft: true, canPageDraggingRight: true
        ))

        middle.carousel.contentOffset = CGPoint(x: 0, y: 0)
        let leftCtx = ScrollViewMetrics.horizontalContext(of: middle.carousel)
        #expect(!ScrollRules.nestedHorizontalShouldConsume(
            dx: 200, nested: leftCtx, canPageDraggingLeft: true, canPageDraggingRight: true
        ))

        // On first page at left edge, no previous page exists -> carousel keeps bounce.
        pager.selectPage(at: 0, animated: false)
        #expect(ScrollRules.nestedHorizontalShouldConsume(
            dx: 200, nested: leftCtx, canPageDraggingLeft: true, canPageDraggingRight: false
        ))
    }

    // MARK: - Rich TabItem preservation

    @Test("passing UnderlineTabBarView(items:) to SlidePagerViewController preserves icons, badges, and attributed titles")
    func richTabItemsSurviveViewDidLoadAndReloadTabTitles() {
        let icon = UIImage(systemName: "flame")
        let selectedIcon = UIImage(systemName: "flame.fill")
        let attributed = NSAttributedString(string: "Featured", attributes: [.foregroundColor: UIColor.systemPurple])
        let bar = UnderlineTabBarView(items: [
            UnderlineTabBarView.TabItem(title: "Feed", image: icon, selectedImage: selectedIcon, badge: "3"),
            UnderlineTabBarView.TabItem(attributedTitle: attributed),
        ])
        let pages = [
            ContractListPage(title: "Feed"),
            ContractListPage(title: "Grid"),
        ]
        let pager = SlidePagerViewController(
            header: UIView(),
            headerHeight: 200,
            tabBar: bar,
            pages: pages
        )
        load(pager)

        #expect(bar.buttons.count == 2)
        #expect(bar.buttons[0].item.image === icon)
        #expect(bar.buttons[0].item.selectedImage === selectedIcon)
        #expect(bar.buttons[0].item.badge == "3")
        #expect(bar.buttons[1].item.attributedTitle == attributed)

        pages[0].title = "Home"
        pager.reloadTabTitles()
        #expect(bar.buttons[0].item.title == "Home")
        #expect(bar.buttons[0].item.badge == "3")
        #expect(bar.buttons[0].item.image === icon)
        #expect(bar.buttons[1].item.attributedTitle == attributed)
    }

    // MARK: - Child UIPageViewController tabs

    @Test("child UIPageViewController takes horizontal priority, respects SlidePagerNestedPaging, and coordinates vertical scroll")
    func childPageViewControllerCoordination() throws {
        @MainActor
        final class DataSourceChildPager: UIPageViewController, UIPageViewControllerDataSource {
            let subpages: [ContractListPage]
            var dataSourceQueryCount = 0

            init(subpages: [ContractListPage]) {
                self.subpages = subpages
                super.init(transitionStyle: .scroll, navigationOrientation: .horizontal)
                dataSource = self
                setViewControllers([subpages[0]], direction: .forward, animated: false)
            }

            @available(*, unavailable)
            required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

            func pageViewController(
                _ pageViewController: UIPageViewController,
                viewControllerBefore viewController: UIViewController
            ) -> UIViewController? {
                dataSourceQueryCount += 1
                guard let index = subpages.firstIndex(where: { $0 === viewController }), index > 0 else {
                    return nil
                }
                return subpages[index - 1]
            }

            func pageViewController(
                _ pageViewController: UIPageViewController,
                viewControllerAfter viewController: UIViewController
            ) -> UIViewController? {
                dataSourceQueryCount += 1
                guard let index = subpages.firstIndex(where: { $0 === viewController }), index < subpages.count - 1 else {
                    return nil
                }
                return subpages[index + 1]
            }
        }

        @MainActor
        final class ProtocolChildPager: UIPageViewController, UIPageViewControllerDataSource, SlidePagerNestedPaging {
            let subpages: [ContractListPage]
            var dataSourceQueryCount = 0
            var currentIndex = 0

            var canNavigateBackward: Bool { currentIndex > 0 }
            var canNavigateForward: Bool { currentIndex < subpages.count - 1 }

            init(subpages: [ContractListPage]) {
                self.subpages = subpages
                super.init(transitionStyle: .scroll, navigationOrientation: .horizontal)
                dataSource = self
                setViewControllers([subpages[0]], direction: .forward, animated: false)
            }

            @available(*, unavailable)
            required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

            func pageViewController(
                _ pageViewController: UIPageViewController,
                viewControllerBefore viewController: UIViewController
            ) -> UIViewController? {
                dataSourceQueryCount += 1
                return nil
            }

            func pageViewController(
                _ pageViewController: UIPageViewController,
                viewControllerAfter viewController: UIViewController
            ) -> UIViewController? {
                dataSourceQueryCount += 1
                return nil
            }
        }

        let sub1 = ContractListPage(title: "Sub 1")
        let sub2 = ContractListPage(title: "Sub 2")
        let childPager = DataSourceChildPager(subpages: [sub1, sub2])
        childPager.title = "Deck"

        let protocolSub1 = ContractListPage(title: "Proto 1")
        let protocolSub2 = ContractListPage(title: "Proto 2")
        let protocolChild = ProtocolChildPager(subpages: [protocolSub1, protocolSub2])
        protocolChild.title = "Proto"

        let singlePage = ContractListPage(title: "Single")
        let pager = SlidePagerViewController(
            header: UIView(),
            headerHeight: 200,
            tabBar: RecordingTabBar(),
            pages: [singlePage, childPager, protocolChild]
        )
        load(pager)

        // Single-page tab keeps existing coordination unchanged.
        #expect(!singlePage.tableView.gestureRecognizerShouldBegin(singlePage.tableView.panGestureRecognizer))

        // Select child UIPageViewController tab (dataSource fallback).
        pager.selectPage(at: 1, animated: false)
        pager.view.layoutIfNeeded()

        let childPagingScroll = try #require(
            childPager.view.subviews.compactMap { $0 as? UIScrollView }.first
        )
        #expect(PageTransitionCoordinator.owningPageViewController(for: childPagingScroll) === childPager)
        #expect(!childPagingScroll.scrollsToTop)
        #expect(!childPagingScroll.delaysContentTouches)

        // First sub-page: can drag left (next sub-page), cannot drag right (hands off to Single).
        let firstCap = PageTransitionCoordinator.horizontalCapability(for: childPagingScroll)
        #expect(firstCap == ScrollRules.HorizontalScrollCapability(
            canScrollDraggingLeft: true,
            canScrollDraggingRight: false
        ))

        // Active sub-page scroll view is automatically unwrapped and coordinated with header.
        #expect(!sub1.tableView.gestureRecognizerShouldBegin(sub1.tableView.panGestureRecognizer))
        #expect(!pager.outerScrollView.scrollsToTop)

        // Switch child sub-page programmatically while header is expanded -> refreshCurrentPageScrollView syncs sub2.
        sub2.loadViewIfNeeded()
        sub2.tableView.contentOffset = CGPoint(x: 0, y: 120)
        childPager.setViewControllers([sub2], direction: .forward, animated: false)
        pager.refreshCurrentPageScrollView()
        #expect(close(sub2.tableView.contentOffset.y, 0))
        #expect(!sub2.tableView.gestureRecognizerShouldBegin(sub2.tableView.panGestureRecognizer))

        // Last sub-page: cannot drag left (hands off to next parent tab), can drag right (prev sub-page).
        let lastCap = PageTransitionCoordinator.horizontalCapability(for: childPagingScroll)
        #expect(lastCap == ScrollRules.HorizontalScrollCapability(
            canScrollDraggingLeft: false,
            canScrollDraggingRight: true
        ))

        // SlidePagerNestedPaging takes precedence without calling dataSource.
        pager.selectPage(at: 2, animated: false)
        pager.view.layoutIfNeeded()
        let protoScroll = try #require(
            protocolChild.view.subviews.compactMap { $0 as? UIScrollView }.first
        )
        let protoCap = PageTransitionCoordinator.horizontalCapability(for: protoScroll)
        #expect(protoCap == ScrollRules.HorizontalScrollCapability(
            canScrollDraggingLeft: true,
            canScrollDraggingRight: false
        ))
        #expect(protocolChild.dataSourceQueryCount == 0)

        // Replacing pages clears pan policies from child sub-page scroll views too.
        pager.pages = [ContractListPage(title: "Fresh")]
        #expect(sub1.tableView.gestureRecognizerShouldBegin(sub1.tableView.panGestureRecognizer))
        #expect(sub2.tableView.gestureRecognizerShouldBegin(sub2.tableView.panGestureRecognizer))
    }
}
