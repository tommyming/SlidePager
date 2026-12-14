import UIKit
import Testing
@testable import SlidePager

private final class TestListPage: UIViewController, SlidePagerPage {
    let tableView = UITableView()

    var pageScrollView: UIScrollView? { tableView }

    init(title: String) {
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
    }
}

/// Proves `pages` is `open`: this subclass lives outside the SlidePager module.
@MainActor
private final class OverridingPager: SlidePagerViewController {
    var assignedPageCounts: [Int] = []

    override var pages: [UIViewController] {
        get { super.pages }
        set {
            assignedPageCounts.append(newValue.count)
            super.pages = newValue
        }
    }
}

@MainActor
private final class SuperInitAfterLoadPager: SlidePagerViewController {
    override init() {
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        headerView = UIView()
        currentHeaderHeight = 180
        pages = [
            TestListPage(title: "Alpha"),
            TestListPage(title: "Beta"),
        ]
    }
}

@MainActor
private final class SuperInitBeforeLoadPager: SlidePagerViewController {
    let customLabel: String

    init(customLabel: String) {
        self.customLabel = customLabel
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        pages = [
            TestListPage(title: customLabel),
            TestListPage(title: "Second"),
        ]
        headerView = UIView()
        currentHeaderHeight = 140
        super.viewDidLoad()
    }
}

@MainActor
private final class DelegateRecorder: SlidePagerDelegate {
    var selections: [Int] = []
    var transitions: [Int] = []
    var states: [StickyState] = []
    var scrolledViews: [UIScrollView] = []
    var dragBegins = 0
    var dragEnds: [Bool] = []
    var decelerations = 0

    func slidePager(_ pager: SlidePagerViewController, scrollViewDidScroll scrollView: UIScrollView) {
        scrolledViews.append(scrollView)
    }

    func slidePager(_ pager: SlidePagerViewController, scrollViewWillBeginDragging scrollView: UIScrollView) {
        dragBegins += 1
    }

    func slidePager(
        _ pager: SlidePagerViewController,
        scrollViewDidEndDragging scrollView: UIScrollView,
        willDecelerate decelerate: Bool
    ) {
        dragEnds.append(decelerate)
    }

    func slidePager(_ pager: SlidePagerViewController, scrollViewDidEndDecelerating scrollView: UIScrollView) {
        decelerations += 1
    }

    func slidePager(_ pager: SlidePagerViewController, didSelectTabAt index: Int) {
        selections.append(index)
    }

    func slidePager(_ pager: SlidePagerViewController, didTransitionToPageAt index: Int) {
        transitions.append(index)
    }

    func slidePager(_ pager: SlidePagerViewController, didChangeStickyState state: StickyState) {
        states.append(state)
    }
}

@MainActor
@Suite(.tags(.uiKitHeadless))
struct SlidePagerViewControllerTests {

    private func makePager() -> SlidePagerViewController {
        let pages = [
            TestListPage(title: "One"),
            TestListPage(title: "Two"),
            TestListPage(title: "Three"),
        ]
        return SlidePagerViewController(
            header: UIView(),
            headerHeight: 200,
            tabBar: UnderlineTabBarView(titles: ["One", "Two", "Three"]),
            pages: pages
        )
    }

    /// Loads the pager with a concrete size, since unit-test views have no window.
    private func load(_ pager: SlidePagerViewController) {
        pager.loadViewIfNeeded()
        pager.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        pager.view.layoutIfNeeded()
    }

    @Test("Initial selection and sticky state")
    func initialSelectionAndStickyState() {
        let pager = makePager()
        load(pager)

        #expect(pager.selectedIndex == 0)
        #expect(pager.stickyState == .expanded)
        #expect(pager.currentHeaderHeight == 200)
        #expect(pager.pages.count == 3)
    }

    @Test("Programmatic select notifies the delegate")
    func programmaticSelectNotifiesDelegate() {
        let pager = makePager()
        load(pager)

        let recorder = DelegateRecorder()
        pager.delegate = recorder
        pager.selectPage(at: 2, animated: false)

        #expect(pager.selectedIndex == 2)
        #expect(recorder.transitions == [2])
    }

    @Test("Selecting the same page is a no-op")
    func selectingSamePageIsNoOp() {
        let pager = makePager()
        load(pager)
        let recorder = DelegateRecorder()
        pager.delegate = recorder

        pager.selectPage(at: 0, animated: false)

        #expect(pager.selectedIndex == 0)
        #expect(recorder.transitions.isEmpty)
    }

    @Test("Sticky state changes fire the delegate")
    func stickyStateChangesFireDelegate() {
        let pager = makePager()
        load(pager)

        let recorder = DelegateRecorder()
        pager.delegate = recorder

        // Collapse fully by driving the outer scroll view to its sticky point.
        pager.outerScrollView.setContentOffset(CGPoint(x: 0, y: 200), animated: false)
        #expect(pager.stickyState == .collapsed)
        #expect(recorder.states.contains(.collapsed))

        // And expand again.
        pager.outerScrollView.setContentOffset(CGPoint(x: 0, y: 0), animated: false)
        #expect(pager.stickyState == .expanded)
    }

    @Test("Outer scroll view events are forwarded to the delegate")
    func outerScrollEventsAreForwarded() {
        let pager = makePager()
        load(pager)
        let recorder = DelegateRecorder()
        pager.delegate = recorder

        pager.outerScrollView.setContentOffset(CGPoint(x: 0, y: 50), animated: false)
        #expect(recorder.scrolledViews.contains { $0 === pager.outerScrollView })
        #expect(recorder.scrolledViews.allSatisfy { $0 === pager.outerScrollView })

        pager.scrollViewWillBeginDragging(pager.outerScrollView)
        pager.scrollViewDidEndDragging(pager.outerScrollView, willDecelerate: true)
        pager.scrollViewDidEndDecelerating(pager.outerScrollView)
        #expect(recorder.dragBegins == 1)
        #expect(recorder.dragEnds == [true])
        #expect(recorder.decelerations == 1)
    }

    @Test("Expanded header pins page scrolling")
    func expandedHeaderPinsPageScrolling() {
        let pager = makePager()
        load(pager)

        pager.selectPage(at: 1, animated: false)
        let page = pager.pages[1] as! TestListPage

        // While the header is visible, any attempt to scroll the page is
        // pinned back to its top resting offset.
        page.tableView.contentOffset = CGPoint(x: 0, y: 80)
        #expect(abs(page.tableView.contentOffset.y) < ScrollRules.epsilon + 0.1)
    }

    @Test("Collapsed header lets the page scroll")
    func collapsedHeaderLetsPageScroll() {
        let pager = makePager()
        load(pager)

        let page = pager.pages[0] as! TestListPage
        page.tableView.contentSize = CGSize(width: 390, height: 4000)

        pager.outerScrollView.setContentOffset(CGPoint(x: 0, y: 200), animated: false)
        #expect(pager.stickyState == .collapsed)

        page.tableView.contentOffset = CGPoint(x: 0, y: 80)
        #expect(abs(page.tableView.contentOffset.y - 80) < ScrollRules.epsilon + 0.1)
        #expect(abs(pager.outerScrollView.contentOffset.y - 200) < ScrollRules.epsilon + 0.1)
    }

    @Test("Outer content extends by the header height")
    func outerContentExtendsByHeaderHeight() {
        let pager = makePager()
        load(pager)

        #expect(
            pager.outerScrollView.contentSize.height > pager.outerScrollView.bounds.height + 100,
            "outer content must be taller than the viewport or a drag cannot collapse the header"
        )
    }

    @Test("Expanded header page pan yields so the header can collapse")
    func expandedHeaderPagePanYieldsForCollapse() {
        let pager = makePager()
        load(pager)
        let page = pager.pages[0] as! TestListPage

        // iOS requires the scroll view to remain its pan's delegate.
        #expect(page.tableView.panGestureRecognizer.delegate === page.tableView)
        #expect(
            !page.tableView.gestureRecognizerShouldBegin(page.tableView.panGestureRecognizer),
            "while the header is expanded, a vertical drag on the page must fail so the header can collapse"
        )
    }

    @Test("Collapse pan covers the page controller")
    func collapsePanCoversPageController() {
        let pager = makePager()
        load(pager)
        #expect(
            gestureRecognizers(in: pager.view).contains { $0.name == StickyPanBypass.collapsePanName },
            "a drag on the page controller needs a pan that can collapse the header"
        )
    }

    @Test("Paging scroll view stays its own pan delegate")
    func pagingScrollViewStaysOwnPanDelegate() throws {
        let pager = makePager()
        load(pager)
        let paging = try #require(
            scrollViews(in: pager.view).first {
                $0 !== pager.outerScrollView && !($0 is UITableView) && $0.bounds.height > 100
            }
        )
        #expect(paging.panGestureRecognizer.delegate === paging)
        #expect(!paging.delaysContentTouches)
    }

    @Test("Paging scroll view tracks with the outer pan")
    func pagingScrollViewTracksWithOuterPan() throws {
        let pager = makePager()
        load(pager)

        let candidates = scrollViews(in: pager.view).filter {
            $0 !== pager.outerScrollView && !($0 is UITableView)
        }
        // The page controller's queuing scroll view is the tall horizontal one,
        // not the tab bar's short scroller.
        let pagingScrollView = try #require(
            candidates.first { $0.bounds.height > 100 },
            "UIPageViewController should host a horizontal scroll view"
        )
        let outerPan = pager.outerScrollView.panGestureRecognizer
        let allowed = outerPan.delegate?.gestureRecognizer?(
            outerPan,
            shouldRecognizeSimultaneouslyWith: pagingScrollView.panGestureRecognizer
        )
        #expect(allowed == true)
        #expect(pagingScrollView.isScrollEnabled)
    }

    @Test("A vertical paging offset cannot shift the page")
    func verticalPagingOffsetCannotShiftPage() throws {
        let pager = makePager()
        load(pager)
        let paging = try #require(
            scrollViews(in: pager.view).first {
                $0 !== pager.outerScrollView && !($0 is UITableView) && $0.bounds.height > 100
            }
        )
        let page = pager.pages[0]
        let before = page.view.convert(page.view.bounds, to: pager.view).minY
        paging.setContentOffset(CGPoint(x: paging.contentOffset.x, y: 18), animated: false)
        #expect(abs(paging.contentOffset.y) < 1)
        let after = page.view.convert(page.view.bounds, to: pager.view).minY
        #expect(abs(after - before) < 1)
    }

    @Test("A coordinated page scroll view does not delay the second drag")
    func coordinatedPageScrollViewDoesNotDelaySecondDrag() {
        let pager = makePager()
        load(pager)
        let page = pager.pages[0] as! TestListPage
        #expect(!page.tableView.delaysContentTouches)
    }

    @Test("Outer pan recognizes simultaneously with the page pan")
    func outerPanRecognizesSimultaneouslyWithPagePan() {
        let pager = makePager()
        load(pager)
        let page = pager.pages[0] as! TestListPage

        let outerPan = pager.outerScrollView.panGestureRecognizer
        let pagePan = page.tableView.panGestureRecognizer
        let allowed = outerPan.delegate?.gestureRecognizer?(
            outerPan,
            shouldRecognizeSimultaneouslyWith: pagePan
        )
        #expect(
            allowed == true,
            "the outer pan delegate must allow the page pan to track so the header can collapse first"
        )
    }

    @Test("Header height update preserves the pinned state")
    func headerHeightUpdatePreservesPinnedState() {
        let pager = makePager()
        load(pager)

        // Collapse fully (outer offset == header height).
        pager.outerScrollView.setContentOffset(CGPoint(x: 0, y: 200), animated: false)
        #expect(pager.stickyState == .collapsed)

        // Growing the header while collapsed keeps it collapsed.
        pager.updateHeaderHeight(300, animated: false)
        pager.view.layoutIfNeeded()
        #expect(pager.currentHeaderHeight == 300)
        #expect(pager.stickyState == .collapsed)

        // Shrinking while collapsed keeps it collapsed, too.
        pager.updateHeaderHeight(120, animated: false)
        pager.view.layoutIfNeeded()
        #expect(pager.currentHeaderHeight == 120)
        #expect(pager.stickyState == .collapsed)
    }

    @Test("Assigning pages reloads tabs and shows the replacement")
    func assigningPagesReloadsTabsAndShowsReplacement() {
        let bar = UnderlineTabBarView(titles: ["One", "Two", "Three"])
        let pager = SlidePagerViewController(
            header: UIView(),
            headerHeight: 200,
            tabBar: bar,
            pages: [
                TestListPage(title: "One"),
                TestListPage(title: "Two"),
                TestListPage(title: "Three"),
            ]
        )
        load(pager)

        let replacement = TestListPage(title: "Replacement")
        pager.pages = [replacement]
        pager.view.layoutIfNeeded()

        #expect(pager.pages.count == 1)
        #expect(pager.pages[0] === replacement)
        #expect(pager.selectedIndex == 0)
        #expect(bar.buttons.map(\.accessibilityLabel) == ["Replacement"])
    }

    @Test("Assigning selectedIndex configures the page from outside")
    func assigningSelectedIndexConfiguresPageFromOutside() {
        let pager = makePager()
        let recorder = DelegateRecorder()
        pager.delegate = recorder

        pager.selectedIndex = 2
        load(pager)

        #expect(pager.selectedIndex == 2)
        #expect(recorder.transitions.isEmpty, "a pre-load assignment is the initial page, not a transition")

        pager.selectedIndex = 1
        #expect(pager.selectedIndex == 1)
        #expect(recorder.transitions == [1])

        pager.selectedIndex = 99
        #expect(pager.selectedIndex == 1)
        #expect(recorder.transitions == [1])
    }

    @Test("Assigning stickyState scrolls the header")
    func assigningStickyStateScrollsHeader() {
        let pager = makePager()
        load(pager)
        let recorder = DelegateRecorder()
        pager.delegate = recorder

        pager.stickyState = .collapsed
        #expect(pager.stickyState == .collapsed)
        #expect(abs(pager.outerScrollView.contentOffset.y - 200) < 1)
        #expect(recorder.states.contains(.collapsed))

        pager.stickyState = .partiallyCollapsed(progress: 0.25)
        #expect(abs(pager.outerScrollView.contentOffset.y - 50) < 1)
        if case .partiallyCollapsed(let progress) = pager.stickyState {
            #expect(abs(progress - 0.25) < 0.02)
        } else {
            Issue.record("expected a partial collapse")
        }

        pager.stickyState = .expanded
        #expect(pager.stickyState == .expanded)
        #expect(abs(pager.outerScrollView.contentOffset.y) < 1)
    }

    @Test("Assigning stickyState before load is applied on layout")
    func assigningStickyStateBeforeLoadAppliesOnLayout() {
        let pager = makePager()
        pager.stickyState = .collapsed
        #expect(pager.stickyState == .collapsed)

        load(pager)

        #expect(pager.stickyState == .collapsed)
        #expect(abs(pager.outerScrollView.contentOffset.y - 200) < 1)
    }

    @Test("Assigning header, tab bar, and header height configures the pager")
    func assigningHeaderTabBarAndHeightConfiguresPager() {
        let pager = makePager()
        load(pager)

        let header = UIView()
        pager.headerView = header
        #expect(pager.headerView === header)
        #expect(header.superview != nil)

        let bar = UnderlineTabBarView(titles: ["Unused"])
        pager.tabBarView = bar
        pager.view.layoutIfNeeded()
        #expect(pager.tabBarView === bar)
        #expect(bar.buttons.map(\.accessibilityLabel) == ["One", "Two", "Three"])
        #expect(bar.superview != nil)

        pager.currentHeaderHeight = 80
        pager.view.layoutIfNeeded()
        #expect(pager.currentHeaderHeight == 80)
    }

    @Test("A subclass in another module can override open state")
    func subclassInAnotherModuleCanOverrideOpenState() {
        let pager = OverridingPager(
            header: UIView(),
            headerHeight: 200,
            tabBar: UnderlineTabBarView(titles: ["One"]),
            pages: [TestListPage(title: "One")]
        )
        let extra = TestListPage(title: "Extra")
        pager.pages = [TestListPage(title: "One"), extra]

        #expect(pager.assignedPageCounts == [2])
        #expect(pager.pages.count == 2)
        #expect(pager.pages[1] === extra)
    }

    @Test("No header means the tab bar pins immediately")
    func noHeaderPinsTabBarImmediately() {
        let pages = [TestListPage(title: "One"), TestListPage(title: "Two")]
        let pager = SlidePagerViewController(
            tabBar: UnderlineTabBarView(titles: ["One", "Two"]),
            pages: pages
        )
        load(pager)

        #expect(pager.currentHeaderHeight == 0)
        #expect(pager.stickyState == .collapsed)
    }

    @Test("Zero-argument init loads cleanly and accepts configuration later")
    func zeroArgumentInitLoadsCleanlyAndAcceptsLaterConfiguration() {
        let pager = SlidePagerViewController()
        load(pager)

        #expect(pager.pages.isEmpty)
        #expect(pager.headerView == nil)
        #expect(pager.currentHeaderHeight == 0)
        #expect(pager.tabBarView is UnderlineTabBarView)

        let recorder = DelegateRecorder()
        pager.delegate = recorder

        pager.headerView = UIView()
        pager.currentHeaderHeight = 160
        pager.pages = [
            TestListPage(title: "First"),
            TestListPage(title: "Second"),
        ]
        pager.view.layoutIfNeeded()

        #expect(pager.pages.count == 2)
        #expect(pager.currentHeaderHeight == 160)
        #expect(pager.selectedIndex == 0)
        #expect(recorder.transitions.isEmpty, "setting initial pages after empty load is not a transition")
        let bar = pager.tabBarView as? UnderlineTabBarView
        #expect(bar?.buttons.map(\.accessibilityLabel) == ["First", "Second"])

        pager.selectPage(at: 1, animated: false)
        #expect(pager.selectedIndex == 1)
        #expect(recorder.transitions == [1])
    }

    @Test("Subclass can call super.init() with nothing and configure after super.viewDidLoad()")
    func subclassConfiguresAfterSuperViewDidLoad() {
        let pager = SuperInitAfterLoadPager()
        load(pager)

        #expect(pager.pages.count == 2)
        #expect(pager.currentHeaderHeight == 180)
        #expect(pager.stickyState == .expanded)
        let bar = pager.tabBarView as? UnderlineTabBarView
        #expect(bar?.buttons.map(\.accessibilityLabel) == ["Alpha", "Beta"])

        pager.outerScrollView.setContentOffset(CGPoint(x: 0, y: 180), animated: false)
        #expect(pager.stickyState == .collapsed)
    }

    @Test("Subclass can call super.init() with nothing and configure before super.viewDidLoad()")
    func subclassConfiguresBeforeSuperViewDidLoad() {
        let pager = SuperInitBeforeLoadPager(customLabel: "Home")
        load(pager)

        #expect(pager.customLabel == "Home")
        #expect(pager.pages.count == 2)
        #expect(pager.currentHeaderHeight == 140)
        #expect(pager.stickyState == .expanded)
        let bar = pager.tabBarView as? UnderlineTabBarView
        #expect(bar?.buttons.map(\.accessibilityLabel) == ["Home", "Second"])
    }

    @Test("Subclass inheriting zero-argument init can be created with nothing")
    func subclassInheritingZeroArgumentInitCanBeCreatedEmpty() {
        let pager = OverridingPager()
        pager.pages = [TestListPage(title: "Inherited")]
        load(pager)

        #expect(pager.assignedPageCounts == [1])
        #expect(pager.pages.count == 1)
        #expect(pager.selectedIndex == 0)
    }

    @Test("Touching the collapse pan fires touch-down before pan begins")
    func touchingCollapsePanFiresTouchDownBeforePanBegins() throws {
        let pan = HeaderCollapsePan()
        var touched = false
        pan.onTouchDown = { touched = true }
        pan.touchesBegan([], with: UIEvent())
        #expect(touched)
    }

    // MARK: - Traversal helpers

    private func gestureRecognizers(in view: UIView) -> [UIGestureRecognizer] {
        var found = view.gestureRecognizers ?? []
        for subview in view.subviews {
            found.append(contentsOf: gestureRecognizers(in: subview))
        }
        return found
    }

    private func scrollViews(in view: UIView) -> [UIScrollView] {
        var found: [UIScrollView] = []
        if let scrollView = view as? UIScrollView {
            found.append(scrollView)
        }
        for subview in view.subviews {
            found.append(contentsOf: scrollViews(in: subview))
        }
        return found
    }
}
