import UIKit

/// A sticky-header, tabbed, paged container view controller.
///
/// Everything lives inside one vertical `UIScrollView` (the "outer scroll
/// view"):
///
/// ```
/// ┌──────────────────────────┐
/// │  header view             │  scrolls away; collapses fully
/// │  tab bar                 │  pins below the top safe-area inset
/// │  ┌────────────────────┐  │
/// │  │ UIPageViewController│ │  horizontal, scroll style; full height
/// │  └────────────────────┘  │
/// └──────────────────────────┘
/// ```
///
/// Scroll coordination combines simultaneous pan recognition with explicit
/// offset invariants (`ScrollRules`). Vertical handoffs and flick coasting are
/// owned by `HeaderHandoffCoordinator`, page transitions and swipe indicator
/// tracking by `PageTransitionCoordinator`, and page scroll view observations
/// by `PageScrollObserverRegistry`.
open class SlidePagerViewController: UIViewController {

    // MARK: - Public state
    //
    // These properties are `open` so a client module can read, override, and
    // configure them. Assignment applies the change; call through to `super`
    // when overriding.

    /// The child view controllers, in tab order.
    ///
    /// Assigning replaces the pages and reloads the tab bar. The array must
    /// not be empty. The current index is kept when it is still valid, and
    /// clamped otherwise.
    open var pages: [UIViewController] {
        get { _pages }
        set { configurePages(newValue) }
    }

    /// The index of the currently displayed page.
    ///
    /// Assigning selects that page without animation, the same as
    /// `selectPage(at:animated:)` with `animated: false`. An index outside
    /// `pages` is ignored.
    open var selectedIndex: Int {
        get { _selectedIndex }
        set { configureSelectedIndex(newValue) }
    }

    /// The current sticky state of the header.
    ///
    /// Assigning scrolls the header to that collapse. `.expanded` opens it,
    /// `.collapsed` pins the tab bar, and `.partiallyCollapsed` stops in
    /// between.
    open var stickyState: StickyState {
        get { _stickyState }
        set { configureStickyState(newValue) }
    }

    /// Optional observer for tab, page, and sticky events.
    open weak var delegate: SlidePagerDelegate?

    /// The header view, if one was provided.
    ///
    /// Assigning installs the new view above the tab bar. Pass `nil` to remove
    /// the header.
    open var headerView: UIView? {
        get { _headerView }
        set { setHeaderView(newValue) }
    }

    /// The tab bar view.
    ///
    /// Assigning installs the new bar, reloads titles from `pages`, and keeps
    /// the current selection.
    open var tabBarView: SlidePagerTabBarView {
        get { _tabBar }
        set { setTabBarView(newValue) }
    }

    /// The current header height, resolved from `updateHeaderHeight(_:animated:)`
    /// or the header's fitting size.
    ///
    /// Assigning sets an explicit height without animation, the same as
    /// `updateHeaderHeight(_:animated:)` with `animated: false`.
    open var currentHeaderHeight: CGFloat {
        get { resolvedHeaderHeight }
        set { updateHeaderHeight(newValue, animated: false) }
    }

    /// The outer vertical scroll view hosting the header, tab bar, and pages.
    ///
    /// Exposed for common customization such as attaching a `UIRefreshControl`
    /// to pull-to-refresh the pager. SlidePager manages this scroll view's
    /// `delegate` and `contentInsetAdjustmentBehavior`; avoid replacing them.
    public var scrollView: UIScrollView { outerScrollView }

    // MARK: - Views

    /// The concrete outer scroll view (internal; public access goes through `scrollView`).
    let outerScrollView = StickyScrollView()
    private let contentView = UIView()
    private let headerContainer = UIView()
    private let pageHostView = UIView()
    private let pageViewController: UIPageViewController

    private var _pages: [UIViewController]
    private var _selectedIndex: Int = 0
    private var _stickyState: StickyState = .expanded
    /// Set before the first layout so a pre-load `stickyState` assignment is
    /// applied once the header height is known.
    private var requestedStickyState: StickyState?
    private var _headerView: UIView?
    private var _tabBar: SlidePagerTabBarView
    private weak var installedTabBar: UIView?
    private var tabBarEdgeConstraints: [NSLayoutConstraint] = []
    private var pageHostTop: NSLayoutConstraint?

    // MARK: - Layout state

    private var explicitHeaderHeight: CGFloat?
    private var resolvedHeaderHeight: CGFloat = 0
    private var contentViewHeight: NSLayoutConstraint!
    private var headerTop: NSLayoutConstraint!
    private var headerHeight: NSLayoutConstraint!
    private var tabBarHeight: NSLayoutConstraint!
    private var pageHostHeight: NSLayoutConstraint!

    // MARK: - Collaborators & coordination guards

    let transitions = PageTransitionCoordinator()
    let handoff = HeaderHandoffCoordinator()
    private let observerRegistry = PageScrollObserverRegistry()
    private var isEnforcingInvariants = false
    private var isRedirectingOverscroll = false
    private var pendingPageOvershoot: CGFloat?

    var isCoasting: Bool { handoff.isCoasting }

    func startCoast(fingerVelocity: CGFloat) {
        handoff.startCoast(fingerVelocity: fingerVelocity)
    }

    func suspendPageBounces() {
        handoff.suspendPageBounces()
    }

    // MARK: - Init

    /// Creates an empty pager with no header and the default
    /// `UnderlineTabBarView`.
    ///
    /// Configure `pages` (and optionally `headerView`, `tabBarView`,
    /// `currentHeaderHeight`, and `delegate`) before or after the view loads.
    /// Subclasses can call `super.init()` without providing initial pages or a
    /// custom tab bar up front.
    public init() {
        self._headerView = nil
        self.explicitHeaderHeight = nil
        self._tabBar = UnderlineTabBarView(titles: [])
        self._pages = []
        self.pageViewController = UIPageViewController(
            transitionStyle: .scroll,
            navigationOrientation: .horizontal
        )
        super.init(nibName: nil, bundle: nil)
    }

    /// Creates a pager.
    ///
    /// - Parameters:
    ///   - header: An optional header view shown above the tab bar.
    ///   - headerHeight: The header's height. Pass `nil` to derive it from the
    ///     header's autolayout fitting size.
    ///   - tabBar: A tab bar view conforming to `SlidePagerTabBar`.
    ///   - pages: The child view controllers, in tab order. Pages conforming to
    ///     `SlidePagerPage` get nested-scroll coordination; each page's `title`
    ///     is used as its tab title.
    public init<TabBar: UIView>(
        header: UIView? = nil,
        headerHeight: CGFloat? = nil,
        tabBar: TabBar,
        pages: [UIViewController]
    ) where TabBar: SlidePagerTabBar {
        precondition(!pages.isEmpty, "SlidePagerViewController requires at least one page")

        self._headerView = header
        self.explicitHeaderHeight = headerHeight
        self._tabBar = tabBar
        self._pages = pages
        self.pageViewController = UIPageViewController(
            transitionStyle: .scroll,
            navigationOrientation: .horizontal
        )
        super.init(nibName: nil, bundle: nil)
    }

    /// Creates a pager without a header (the tab bar pins immediately).
    public convenience init<TabBar: UIView>(
        tabBar: TabBar,
        pages: [UIViewController]
    ) where TabBar: SlidePagerTabBar {
        self.init(header: nil, headerHeight: nil, tabBar: tabBar, pages: pages)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - View lifecycle

    open override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        configureObservers()
        configureOuterScrollView()
        configureHeader()
        configureTabBar()
        configurePageViewController()
        outerScrollView.delegate = self
        outerScrollView.allowsVerticalPan = { [weak self] velocity in
            guard let self else { return true }
            guard let page = self.currentPageScrollView else { return true }
            let atTop = page.contentOffset.y <= self.topRestingOffset(of: page) + ScrollRules.epsilon
            let pullingDown = velocity.y > ScrollRules.epsilon
            if self.maxStickyOffset <= ScrollRules.epsilon {
                // Headerless pager: leave vertical pans to the page unless the
                // parent scrollView hosts a refreshControl and the user pulls down at top.
                guard self.outerScrollView.refreshControl != nil else { return false }
                return atTop && pullingDown
            }
            let collapsed = self.outerScrollView.contentOffset.y >= self.maxStickyOffset - ScrollRules.epsilon
            guard collapsed else { return true }
            // Header is collapsed. A page that cannot scroll leaves vertical
            // dragging (including bounce) to the outer scroll view; otherwise
            // the page scrolls on its own unless it is at the top and pulling down.
            guard self.pageCanScroll(page) else { return true }
            return atTop && pullingDown
        }

        if !pages.isEmpty {
            let initialIndex = pages.indices.contains(selectedIndex) ? selectedIndex : 0
            let first = pages[initialIndex]
            pageViewController.setViewControllers([first], direction: .forward, animated: false)
            attachObserversIfPossible(for: first)
            if initialIndex != 0 {
                _tabBar.setSelectedIndex(initialIndex, animated: false)
            }
            settleCurrentPage(to: initialIndex, animated: false, notify: false)
        }
    }

    open override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        installPanCoordination()
        applyStickyGeometry(preservingCollapse: true)
        if requestedStickyState != nil {
            applyRequestedStickyStateIfNeeded()
        } else {
            enforceScrollInvariants()
        }
    }

    open override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        // Safe-area changes (Stage Manager, foldables, nav bar visibility)
        // must re-run the sticky geometry from the new insets.
        view.setNeedsLayout()
    }

    // MARK: - Public methods

    /// Programmatically switches to the page at `index`.
    public func selectPage(at index: Int, animated: Bool) {
        transitionToPage(at: index, animated: animated, source: .programmatic)
    }

    /// Replaces the header height, optionally animating. Pass `nil` to re-derive
    /// the height from the header's autolayout fitting size.
    ///
    /// If the header was fully collapsed it stays fully collapsed; otherwise the
    /// current collapse amount is preserved (clamped to the new range).
    public func updateHeaderHeight(_ height: CGFloat?, animated: Bool) {
        explicitHeaderHeight = height
        guard isViewLoaded, pageHostView.superview != nil, view.bounds.width > 0 else { return }
        handoff.stopCoast()
        if animated {
            view.layoutIfNeeded()
            UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState]) {
                self.applyStickyGeometry(preservingCollapse: true)
                self.view.layoutIfNeeded()
            }
        } else {
            applyStickyGeometry(preservingCollapse: true)
            view.setNeedsLayout()
            view.layoutIfNeeded()
        }
        enforceScrollInvariants()
    }

    // MARK: - External configuration

    private func configurePages(_ newPages: [UIViewController]) {
        precondition(!newPages.isEmpty, "SlidePagerViewController requires at least one page")
        if pagesAreIdentical(_pages, newPages) { return }
        let previousPages = _pages
        _pages = newPages
        let index = pages.indices.contains(_selectedIndex) ? _selectedIndex : newPages.count - 1
        guard isViewLoaded, pageHostView.superview != nil else {
            _selectedIndex = index
            return
        }
        handoff.stopCoast()
        handoff.resetDecelTracking()
        transitions.reset(pagingScrollView: pagingScrollView())
        _tabBar.reloadTabs(titles: tabTitles(for: newPages))
        let page = newPages[index]
        let displayed = pageViewController.viewControllers?.first
        pageViewController.setViewControllers([page], direction: .forward, animated: false)
        observerRegistry.detachAll(previousPages: previousPages)
        let indexChanged = index != _selectedIndex
        settleCurrentPage(to: index, animated: false, notify: indexChanged)
        if !indexChanged {
            _tabBar.setSelectedIndex(index, animated: false)
            if displayed !== page, displayed != nil {
                delegate?.slidePager(self, didTransitionToPageAt: index)
            }
        }
    }

    private func configureSelectedIndex(_ index: Int) {
        guard pages.indices.contains(index) else { return }
        guard isViewLoaded, pageHostView.superview != nil else {
            _selectedIndex = index
            return
        }
        transitionToPage(at: index, animated: false, source: .programmatic)
    }

    private func configureStickyState(_ state: StickyState) {
        let geometryReady = isViewLoaded && pageHostView.superview != nil && view.bounds.width > 0
        guard geometryReady else {
            let changed = _stickyState != state
            _stickyState = state
            requestedStickyState = state
            if changed {
                delegate?.slidePager(self, didChangeStickyState: state)
            }
            return
        }
        requestedStickyState = nil
        applyStickyOffset(for: state)
    }

    private func applyRequestedStickyStateIfNeeded() {
        guard let state = requestedStickyState else { return }
        requestedStickyState = nil
        configureStickyState(state)
    }

    private func applyStickyOffset(for state: StickyState) {
        handoff.stopCoast()
        let target: CGFloat
        switch state {
        case .expanded:
            target = minOuterOffset
        case .collapsed:
            target = maxStickyOffset
        case .partiallyCollapsed(let progress):
            let clamped = min(max(progress, 0), 1)
            target = maxStickyOffset * clamped
        }
        if abs(outerScrollView.contentOffset.y - target) > ScrollRules.epsilon {
            outerScrollView.setContentOffset(CGPoint(x: 0, y: target), animated: false)
        }
        enforceScrollInvariants()
    }

    private func setHeaderView(_ header: UIView?) {
        guard _headerView !== header else { return }
        _headerView = header
        guard headerContainer.superview != nil else { return }
        handoff.stopCoast()
        installHeaderView()
        applyStickyGeometry(preservingCollapse: true)
        enforceScrollInvariants()
    }

    private func setTabBarView(_ tabBar: SlidePagerTabBarView) {
        guard _tabBar !== tabBar else { return }
        _tabBar = tabBar
        guard isViewLoaded, pageHostView.superview != nil else { return }
        installTabBar(tabBar)
        applyStickyGeometry(preservingCollapse: true)
        enforceScrollInvariants()
    }

    private func pagesAreIdentical(_ lhs: [UIViewController], _ rhs: [UIViewController]) -> Bool {
        lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { $0 === $1 }
    }

    private func tabTitles(for pages: [UIViewController]) -> [String] {
        pages.enumerated().map { index, page in
            page.title ?? "Tab \(index + 1)"
        }
    }

    // MARK: - View configuration

    private func configureObservers() {
        observerRegistry.onOffsetChange = { [weak self] scrollView, oldOffset in
            self?.pageScrollViewDidChange(scrollView, oldOffset: oldOffset)
        }
        observerRegistry.onPanBegan = { [weak self] scrollView in
            self?.handoff.resetDecelTracking(ifMatching: scrollView)
        }
    }

    private func configureOuterScrollView() {
        outerScrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(outerScrollView)
        NSLayoutConstraint.activate([
            outerScrollView.topAnchor.constraint(equalTo: view.topAnchor),
            outerScrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            outerScrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            outerScrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        contentView.translatesAutoresizingMaskIntoConstraints = false
        outerScrollView.addSubview(contentView)
        contentViewHeight = contentView.heightAnchor.constraint(equalToConstant: 0)
        // Top + bottom pins are what give the scroll view a content size.
        // Height alone does not; without the bottom pin a drag on the page
        // controller has nothing to scroll, so the header never collapses.
        NSLayoutConstraint.activate([
            contentView.widthAnchor.constraint(equalTo: outerScrollView.frameLayoutGuide.widthAnchor),
            contentView.topAnchor.constraint(equalTo: outerScrollView.contentLayoutGuide.topAnchor),
            contentView.bottomAnchor.constraint(equalTo: outerScrollView.contentLayoutGuide.bottomAnchor),
            contentView.leadingAnchor.constraint(equalTo: outerScrollView.contentLayoutGuide.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: outerScrollView.contentLayoutGuide.trailingAnchor),
            contentViewHeight,
        ])
    }

    private func configureHeader() {
        headerContainer.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(headerContainer)
        headerTop = headerContainer.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 0)
        headerHeight = headerContainer.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            headerTop,
            headerHeight,
            headerContainer.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            headerContainer.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
        ])

        installHeaderView()
    }

    private func installHeaderView() {
        for subview in headerContainer.subviews {
            subview.removeFromSuperview()
        }
        guard let header = _headerView else { return }
        header.translatesAutoresizingMaskIntoConstraints = false
        headerContainer.addSubview(header)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: headerContainer.topAnchor),
            header.bottomAnchor.constraint(equalTo: headerContainer.bottomAnchor),
            header.leadingAnchor.constraint(equalTo: headerContainer.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: headerContainer.trailingAnchor),
        ])
    }

    private func configureTabBar() {
        installTabBar(_tabBar)
    }

    private func installTabBar(_ tabBar: SlidePagerTabBarView) {
        NSLayoutConstraint.deactivate(tabBarEdgeConstraints)
        tabBarEdgeConstraints = []
        if let installed = installedTabBar, installed !== tabBar {
            (installed as? SlidePagerTabBar)?.onSelection = nil
            installed.removeFromSuperview()
        }
        installedTabBar = tabBar
        _tabBar = tabBar
        if tabBar.superview !== contentView {
            tabBar.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(tabBar)
        }
        tabBarHeight?.isActive = false
        tabBarHeight = tabBar.heightAnchor.constraint(equalToConstant: max(0, tabBar.preferredHeight))
        tabBarEdgeConstraints = [
            tabBar.topAnchor.constraint(equalTo: headerContainer.bottomAnchor),
            tabBar.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            tabBar.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            tabBarHeight,
        ]
        NSLayoutConstraint.activate(tabBarEdgeConstraints)
        tabBar.onSelection = { [weak self] index in
            self?.tabBarDidSelect(index)
        }
        tabBar.reloadTabs(titles: tabTitles(for: pages))
        guard pageHostView.superview != nil else { return }
        if pages.indices.contains(selectedIndex) {
            tabBar.setSelectedIndex(selectedIndex, animated: false)
        }
        pageHostTop?.isActive = false
        pageHostTop = pageHostView.topAnchor.constraint(equalTo: tabBar.bottomAnchor)
        pageHostTop?.isActive = true
    }

    private func configurePageViewController() {
        let pager = pageViewController
        pager.view.translatesAutoresizingMaskIntoConstraints = false

        pageHostView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(pageHostView)
        pageHostHeight = pageHostView.heightAnchor.constraint(equalToConstant: 0)
        let pageHostTop = pageHostView.topAnchor.constraint(equalTo: _tabBar.bottomAnchor)
        self.pageHostTop = pageHostTop
        NSLayoutConstraint.activate([
            pageHostTop,
            pageHostView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            pageHostView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            pageHostHeight,
        ])

        addChild(pager)
        pageHostView.addSubview(pager.view)
        NSLayoutConstraint.activate([
            pager.view.topAnchor.constraint(equalTo: pageHostView.topAnchor),
            pager.view.bottomAnchor.constraint(equalTo: pageHostView.bottomAnchor),
            pager.view.leadingAnchor.constraint(equalTo: pageHostView.leadingAnchor),
            pager.view.trailingAnchor.constraint(equalTo: pageHostView.trailingAnchor),
        ])
        pager.didMove(toParent: self)
        pager.dataSource = self
        pager.delegate = self

        handoff.attach(
            to: pageHostView,
            host: HeaderHandoffCoordinator.Host(
                outerScrollView: outerScrollView,
                referenceView: { [unowned self] in self.view },
                currentPageScrollView: { [weak self] in self?.currentPageScrollView },
                maxStickyOffset: { [weak self] in self?.maxStickyOffset ?? 0 },
                topRestingOffset: { [weak self] scrollView in self?.topRestingOffset(of: scrollView) ?? 0 },
                maxPageOffset: { [weak self] scrollView in self?.maxPageOffset(of: scrollView) ?? 0 },
                pageCanScroll: { [weak self] scrollView in self?.pageCanScroll(scrollView) ?? false },
                onPanBegan: { [weak self] in self?.observerRegistry.collapseDrag = nil },
                onPanEnded: { [weak self] in self?.observerRegistry.collapseDrag = nil }
            )
        )
        installPanCoordination()
    }

    // MARK: - Sticky geometry

    /// The geometry contract (see README):
    ///
    /// - `headerTop` = top safe-area inset (edge-to-edge under nav bars).
    /// - The page host is as tall as the *fully collapsed* visible area, so the
    ///   maximum outer offset is exactly `headerHeight`: the full collapse
    ///   point at which the tab bar sits below the top safe-area inset.
    ///
    /// content height = topInset + headerHeight + tabBarHeight + pageHostHeight
    /// max offset     = headerHeight
    private func applyStickyGeometry(preservingCollapse: Bool) {
        guard view.bounds.width > 0 else { return }
        let width = view.bounds.width
        let topInset = view.safeAreaInsets.top
        let newHeaderHeight = resolveHeaderHeight(width: width)
        let tabHeight = max(0, _tabBar.preferredHeight)
        let pageHostSize = max(0, view.bounds.height - topInset - tabHeight)

        let oldMax = resolvedHeaderHeight
        let offsetBefore = outerScrollView.contentOffset.y

        headerTop.constant = topInset
        headerHeight.constant = newHeaderHeight
        tabBarHeight.constant = tabHeight
        pageHostHeight.constant = pageHostSize
        contentViewHeight.constant = topInset + newHeaderHeight + tabHeight + pageHostSize

        resolvedHeaderHeight = newHeaderHeight

        // Keep the pinned state stable when the header height changes.
        // A zero previous range is not "pinned" — that is the first layout,
        // and treating it as pinned collapses the header before the user drags.
        if preservingCollapse, abs(oldMax - newHeaderHeight) > ScrollRules.epsilon {
            let target: CGFloat
            let wasPinned = oldMax > ScrollRules.epsilon && offsetBefore >= oldMax - ScrollRules.epsilon
            if wasPinned {
                target = newHeaderHeight
            } else {
                target = min(max(minOuterOffset, offsetBefore), newHeaderHeight)
            }
            if abs(target - offsetBefore) > ScrollRules.epsilon {
                outerScrollView.setContentOffset(CGPoint(x: 0, y: target), animated: false)
            }
        }
    }

    private func resolveHeaderHeight(width: CGFloat) -> CGFloat {
        guard let header = _headerView else { return 0 }
        if let explicit = explicitHeaderHeight { return max(0, explicit) }
        // Hysteresis so fitting-size jitter cannot cause a layout loop.
        let fitting = header.systemLayoutSizeFitting(
            CGSize(width: width, height: 0),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height
        if abs(fitting - resolvedHeaderHeight) <= ScrollRules.epsilon {
            return resolvedHeaderHeight
        }
        return max(0, fitting)
    }

    private var maxStickyOffset: CGFloat { max(0, resolvedHeaderHeight) }

    /// Resting top offset of `outerScrollView` (0 normally, or negative when a
    /// `UIRefreshControl` is actively refreshing).
    private var minOuterOffset: CGFloat { -outerScrollView.adjustedContentInset.top }

    // MARK: - Page transitions

    private enum TransitionSource { case tabBar, programmatic }

    private func tabBarDidSelect(_ index: Int) {
        transitionToPage(at: index, animated: true, source: .tabBar)
    }

    private func transitionToPage(at index: Int, animated: Bool, source: TransitionSource) {
        guard pages.indices.contains(index) else { return }
        let activeTarget = transitions.pendingTargetIndex ?? selectedIndex
        guard index != activeTarget else { return }
        guard isViewLoaded, pageHostView.superview != nil else {
            _selectedIndex = index
            return
        }
        if source == .tabBar {
            delegate?.slidePager(self, didSelectTabAt: index)
        }
        handoff.stopCoast()
        if animated {
            switch transitions.beginAnimatedTransition(to: index) {
            case .queued:
                return
            case .start(let token):
                performAnimatedTransition(to: index, fromReference: selectedIndex, token: token)
            }
        } else {
            transitions.cancelPendingTransition()
            let page = pages[index]
            let direction: UIPageViewController.NavigationDirection = index >= selectedIndex ? .forward : .reverse
            pageViewController.setViewControllers([page], direction: direction, animated: false)
            settleCurrentPage(to: index, animated: false, notify: true)
        }
    }

    private func performAnimatedTransition(to index: Int, fromReference: Int, token: Int) {
        guard pages.indices.contains(index) else { return }
        let page = pages[index]
        let direction: UIPageViewController.NavigationDirection = index >= fromReference ? .forward : .reverse
        attachObserversIfPossible(for: page)
        syncIncomingPageIfNeeded(page)
        pageViewController.setViewControllers([page], direction: direction, animated: true) { [weak self] finished in
            guard let self else { return }
            switch self.transitions.completeAnimatedTransition(
                token: token,
                requestedTarget: index,
                finished: finished,
                visibleIndex: self.visiblePageIndex(),
                selectedIndex: self._selectedIndex
            ) {
            case .ignore:
                return
            case .startQueued(let nextIndex, let landed, let nextToken):
                self.performAnimatedTransition(to: nextIndex, fromReference: landed, token: nextToken)
            case .settle(let settledIndex):
                let changed = settledIndex != self._selectedIndex
                self.settleCurrentPage(to: settledIndex, animated: true, notify: true)
                if !changed {
                    self._tabBar.setSelectedIndex(settledIndex, animated: true)
                }
            }
        }
        attachObserversIfPossible(for: page)
        syncIncomingPageIfNeeded(page)
    }

    private func visiblePageIndex() -> Int? {
        guard let current = pageViewController.viewControllers?.first else { return nil }
        return pages.firstIndex(of: current)
    }

    private func syncIncomingPageIfNeeded(_ page: UIViewController) {
        guard page.isViewLoaded,
              let scrollable = page as? SlidePagerPage,
              let scrollView = scrollable.pageScrollView
        else { return }
        let headerVisible = ScrollRules.pageMustHoldTop(
            outerOffsetY: outerScrollView.contentOffset.y,
            maxStickyOffset: maxStickyOffset
        )
        if headerVisible {
            pinToTopIfNeeded(scrollView)
        }
    }

    private func settleCurrentPage(to index: Int, animated: Bool, notify: Bool) {
        guard pages.indices.contains(index) else { return }
        let changed = index != _selectedIndex
        _selectedIndex = index
        pendingPageOvershoot = nil
        if changed {
            handoff.restorePageBounces()
            handoff.resetDecelTracking()
            observerRegistry.collapseDrag = nil
        }
        attachObserversIfPossible(for: pages[index])
        updateOuterScrollsToTop()
        if notify, changed {
            _tabBar.setSelectedIndex(index, animated: animated)
            delegate?.slidePager(self, didTransitionToPageAt: index)
        }
        // Sync the incoming page to the effective collapse amount so the
        // header/tabs never jump on a page switch.
        enforceScrollInvariants()
    }

    private func updateOuterScrollsToTop() {
        // UIKit disables status-bar scroll-to-top when more than one visible
        // scroll view has `scrollsToTop == true`. Keep the outer scroll view
        // enabled only on pages that have no scroll view of their own.
        outerScrollView.scrollsToTop = (currentPageScrollView == nil)
    }

    // MARK: - Scroll coordination

    private var currentPageScrollView: UIScrollView? {
        guard pages.indices.contains(selectedIndex) else { return nil }
        let page = pages[selectedIndex]
        guard page.isViewLoaded, let scrollable = page as? SlidePagerPage else { return nil }
        return scrollable.pageScrollView
    }

    private var pageShouldScrollNormally: Bool {
        guard outerScrollView.contentOffset.y >= maxStickyOffset - ScrollRules.epsilon else { return false }
        guard let page = currentPageScrollView else { return false }
        return page.contentOffset.y > topRestingOffset(of: page) + ScrollRules.epsilon
    }

    private func attachObserversIfPossible(for page: UIViewController) {
        guard page.isViewLoaded, let scrollable = page as? SlidePagerPage else { return }
        guard let scrollView = scrollable.pageScrollView else { return }
        attachObservers(for: scrollView)
    }

    private func attachObservers(for scrollView: UIScrollView) {
        if scrollView === outerScrollView || scrollView === pagingScrollView() { return }
        observerRegistry.attach(to: scrollView) { [weak self] pan in
            guard let self, let page = pan.view as? UIScrollView else { return true }
            let maxSticky = self.maxStickyOffset
            let canPullDownOuter = maxSticky > ScrollRules.epsilon || self.outerScrollView.refreshControl != nil
            return ScrollRules.pagePanShouldBegin(
                headerVisible: ScrollRules.pageMustHoldTop(
                    outerOffsetY: self.outerScrollView.contentOffset.y,
                    maxStickyOffset: maxSticky
                ),
                velocity: pan.velocity(in: page),
                pageOffsetY: page.contentOffset.y,
                pageTopY: self.topRestingOffset(of: page),
                hasHeader: canPullDownOuter
            )
        }
    }

    private func pageScrollViewDidChange(_ scrollView: UIScrollView, oldOffset: CGPoint?) {
        guard isViewLoaded, !isEnforcingInvariants, !handoff.isApplyingHandoff else { return }
        if scrollView === currentPageScrollView, !handoff.isDriving {
            handoff.continueHeaderCoastIfPageReachedTop(scrollView)
            handoff.takeOverIfPageReachedTop()
        }
        if handoff.isDriving {
            handoff.applyLinkedOffsets()
            updateStickyState(
                collapse: min(max(0, outerScrollView.contentOffset.y), maxStickyOffset),
                maxStickyOffset: maxStickyOffset
            )
            return
        }
        isEnforcingInvariants = true
        defer { isEnforcingInvariants = false }
        if scrollView === currentPageScrollView {
            absorbPageDrag(scrollView, oldOffset: oldOffset)
        }
        applyInvariants()
    }

    /// Applies the two `ScrollRules` invariants to whatever just moved.
    private func enforceScrollInvariants() {
        guard isViewLoaded, !isEnforcingInvariants else { return }
        isEnforcingInvariants = true
        defer { isEnforcingInvariants = false }
        applyInvariants()
    }

    private func applyInvariants() {
        // The driven handoff already wrote both offsets. Pinning here would
        // fight that write and stutter at the boundary.
        if handoff.isDriving {
            updateStickyState(
                collapse: min(max(0, outerScrollView.contentOffset.y), maxStickyOffset),
                maxStickyOffset: maxStickyOffset
            )
            return
        }
        if let current = currentPageScrollView {
            attachObservers(for: current)
        }
        updateOuterScrollsToTop()
        let maxSticky = maxStickyOffset
        var outerY = outerScrollView.contentOffset.y

        // Invariant 1: while the header is visible, every mounted page sits at
        // its top resting offset — the outer scroll view owns vertical pans.
        // A page that is still tracking below its top is scrolling normally;
        // snapping it here is the "content jumps up immediately" bug.
        let headerVisible = ScrollRules.pageMustHoldTop(outerOffsetY: outerY, maxStickyOffset: maxSticky)
        if headerVisible {
            observerRegistry.forEachObservedScrollView { scrollView in
                let top = topRestingOffset(of: scrollView)
                if (scrollView.isTracking || scrollView.isDragging),
                   scrollView.contentOffset.y > top + ScrollRules.epsilon {
                    return
                }
                pinToTopIfNeeded(scrollView)
            }
        }

        // Invariant 2: while the current page is scrolled beyond its top, the
        // outer scroll view sits exactly at the sticky offset — the page owns
        // vertical pans and the tab bar stays pinned.
        if let current = currentPageScrollView {
            let top = topRestingOffset(of: current)
            if ScrollRules.outerMustHoldSticky(
                pageOffsetY: current.contentOffset.y,
                pageTopOffsetY: top,
                outerOffsetY: outerY,
                maxStickyOffset: maxSticky
            ) {
                pin(outerScrollView, toY: maxSticky)
                outerY = maxSticky
            }
        }

        updateStickyState(
            collapse: min(max(0, outerY), maxSticky),
            maxStickyOffset: maxSticky
        )
    }

    private func topRestingOffset(of scrollView: UIScrollView) -> CGFloat {
        -scrollView.adjustedContentInset.top
    }

    private func maxPageOffset(of page: UIScrollView) -> CGFloat {
        let top = topRestingOffset(of: page)
        return max(
            top,
            page.contentSize.height - page.bounds.height + page.adjustedContentInset.bottom
        )
    }

    private func pageCanScroll(_ page: UIScrollView) -> Bool {
        guard page.isScrollEnabled else { return false }
        return maxPageOffset(of: page) > topRestingOffset(of: page) + ScrollRules.epsilon
    }

    private func pinToTopIfNeeded(_ scrollView: UIScrollView) {
        let top = topRestingOffset(of: scrollView)
        if abs(scrollView.contentOffset.y - top) > ScrollRules.epsilon {
            pin(scrollView, toY: top)
        }
    }

    private func pin(_ scrollView: UIScrollView, toY y: CGFloat) {
        var offset = scrollView.contentOffset
        offset.y = y
        scrollView.setContentOffset(offset, animated: false)
    }

    private func updateStickyState(collapse: CGFloat, maxStickyOffset: CGFloat) {
        let state = StickyState.resolve(collapse: collapse, maxStickyOffset: maxStickyOffset)
        guard state != _stickyState else { return }
        _stickyState = state
        delegate?.slidePager(self, didChangeStickyState: state)
    }
}

// MARK: - UIPageViewController data source & delegate

extension SlidePagerViewController: UIPageViewControllerDataSource, UIPageViewControllerDelegate {
    public func pageViewController(
        _ pageViewController: UIPageViewController,
        viewControllerBefore viewController: UIViewController
    ) -> UIViewController? {
        guard let index = pages.firstIndex(of: viewController), index > 0 else { return nil }
        let page = pages[index - 1]
        attachObserversIfPossible(for: page)
        return page
    }

    public func pageViewController(
        _ pageViewController: UIPageViewController,
        viewControllerAfter viewController: UIViewController
    ) -> UIViewController? {
        guard let index = pages.firstIndex(of: viewController), index < pages.count - 1 else { return nil }
        let page = pages[index + 1]
        attachObserversIfPossible(for: page)
        return page
    }

    public func pageViewController(
        _ pageViewController: UIPageViewController,
        willTransitionTo pendingViewControllers: [UIViewController]
    ) {
        transitions.cancelPendingTransition()
        handoff.stopCoast()
        // Observing and syncing the incoming page during the interactive swipe
        // keeps it aligned to the effective collapse amount mid-gesture.
        for page in pendingViewControllers {
            attachObserversIfPossible(for: page)
            syncIncomingPageIfNeeded(page)
        }
    }

    public func pageViewController(
        _ pageViewController: UIPageViewController,
        didFinishAnimating finished: Bool,
        previousViewControllers: [UIViewController],
        transitionCompleted completed: Bool
    ) {
        guard completed, let index = visiblePageIndex() else {
            if !completed {
                pinIndicatorToVisiblePage(avoidingOrigin: nil)
            }
            return
        }
        let changed = index != _selectedIndex
        settleCurrentPage(to: index, animated: false, notify: true)
        if !changed {
            // Ensure the tab bar clears transition tracking and centers the
            // underline even if KVO already advanced `_selectedIndex`.
            _tabBar.setSelectedIndex(index, animated: false)
        }
    }
}

// MARK: - Tab indicator & pan coordination

extension SlidePagerViewController {
    private func installPanCoordination() {
        if let paging = pagingScrollView() {
            transitions.installPagingPanRelay(on: paging)
            transitions.observePagingScroll(on: paging) { [weak self] scrollView, oldOffsetX in
                self?.pagingScrollViewDidScroll(scrollView, oldOffsetX: oldOffsetX)
            }
        }
        if let current = currentPageScrollView {
            attachObservers(for: current)
        }
        updateOuterScrollsToTop()
    }

    private func pagingScrollView() -> UIScrollView? {
        pageViewController.view.subviews.compactMap { $0 as? UIScrollView }.first
    }

    private func pagingScrollViewDidScroll(_ scrollView: UIScrollView, oldOffsetX: CGFloat?) {
        guard let result = transitions.consumePagingScroll(
            scrollView,
            oldOffsetX: oldOffsetX,
            selectedIndex: selectedIndex,
            pageCount: pages.count
        ) else { return }
        switch result {
        case .resting:
            syncSelectionFromVisiblePage()
        case .recentered(let origin):
            pinIndicatorToVisiblePage(avoidingOrigin: origin)
        case .cancelled:
            pinIndicatorToVisiblePage(avoidingOrigin: nil)
        case .follow(let from, let to, let progress):
            _tabBar.setTransitionProgress(from: from, to: to, progress: progress)
        case .unchanged:
            break
        }
    }

    private func pinIndicatorToVisiblePage(avoidingOrigin origin: Int?) {
        guard let index = visiblePageIndex() else { return }
        if index != _selectedIndex {
            settleCurrentPage(to: index, animated: false, notify: true)
        } else if origin == nil || index != origin {
            _tabBar.setSelectedIndex(index, animated: false)
        }
    }

    private func syncSelectionFromVisiblePage() {
        guard transitions.pendingTargetIndex == nil else { return }
        guard let index = visiblePageIndex(), index != selectedIndex else { return }
        settleCurrentPage(to: index, animated: false, notify: true)
    }

    /// Fallback when the page pan is tracking and neither the outer pan nor
    /// `HeaderCollapsePan` is driving: transfer the drag delta to the header.
    private func absorbPageDrag(_ scrollView: UIScrollView, oldOffset: CGPoint?) {
        let tracking = scrollView.isTracking || scrollView.isDragging
        if !tracking {
            if observerRegistry.collapseDrag?.scrollView === scrollView {
                observerRegistry.collapseDrag = nil
            }
            return
        }
        guard !outerScrollView.isTracking && !outerScrollView.isDragging else { return }
        if pageShouldScrollNormally { return }
        if handoff.collapsePan.state == .began || handoff.collapsePan.state == .changed { return }
        if observerRegistry.collapseDrag?.scrollView !== scrollView {
            observerRegistry.collapseDrag = PageScrollObserverRegistry.CollapseDrag(
                scrollView: scrollView,
                pageStart: oldOffset?.y ?? scrollView.contentOffset.y,
                outerStart: outerScrollView.contentOffset.y
            )
        }
        guard let drag = observerRegistry.collapseDrag else { return }
        let transferred = ScrollRules.transferDrag(
            pageOffsetY: scrollView.contentOffset.y,
            pageStartY: drag.pageStart,
            pageTopY: topRestingOffset(of: scrollView),
            outerStartY: drag.outerStart,
            maxStickyOffset: maxStickyOffset
        )
        if abs(transferred.outerY - outerScrollView.contentOffset.y) > ScrollRules.epsilon {
            pin(outerScrollView, toY: transferred.outerY)
        }
        if abs(transferred.pageY - scrollView.contentOffset.y) > ScrollRules.epsilon {
            pin(scrollView, toY: transferred.pageY)
        }
    }
}

// MARK: - Outer scroll view delegate

extension SlidePagerViewController: UIScrollViewDelegate {
    public func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        guard scrollView === outerScrollView else { return }
        handoff.outerScrollViewWillBeginDragging()
        observerRegistry.collapseDrag = nil
    }

    public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === outerScrollView, !handoff.isApplyingHandoff else { return }
        if handoff.isDriving {
            handoff.applyLinkedOffsets()
            updateStickyState(
                collapse: min(max(0, outerScrollView.contentOffset.y), maxStickyOffset),
                maxStickyOffset: maxStickyOffset
            )
            return
        }
        redirectOuterOverscrollToPage()
        enforceScrollInvariants()
    }

    public func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        enforceScrollInvariants()
    }

    public func scrollViewWillEndDragging(
        _ scrollView: UIScrollView,
        withVelocity velocity: CGPoint,
        targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        guard scrollView === outerScrollView else { return }
        // A driven handoff already placed the page on the finger. Animating an
        // extra overshoot from here is the hitch at the end of the transfer.
        // Leave bounce regions alone so UIKit springs back naturally.
        if handoff.isDriving || handoff.didDriveGesture {
            if !handoff.isOuterInBounceRegion() {
                targetContentOffset.pointee = scrollView.contentOffset
            }
            pendingPageOvershoot = nil
            return
        }
        // When a collapse gesture carries past the sticky point, stop the outer
        // scroll view exactly at it and hand the leftover distance to the
        // current page, so scrolling does not stop dead when the tab bar pins.
        let maxSticky = maxStickyOffset
        let overshoot = targetContentOffset.pointee.y - maxSticky
        guard overshoot > ScrollRules.epsilon else { return }
        targetContentOffset.pointee.y = maxSticky
        pendingPageOvershoot = overshoot
    }

    public func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        guard scrollView === outerScrollView else { return }
        if !decelerate { applyPendingOvershoot() }
    }

    public func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard scrollView === outerScrollView else { return }
        applyPendingOvershoot()
    }

    private func applyPendingOvershoot() {
        guard let overshoot = pendingPageOvershoot else { return }
        pendingPageOvershoot = nil
        guard let page = currentPageScrollView, page.isScrollEnabled else { return }
        let top = topRestingOffset(of: page)
        let maxY = maxPageOffset(of: page)
        guard maxY > top + ScrollRules.epsilon else { return }
        let base = max(top, page.contentOffset.y)
        let target = min(base + overshoot, maxY)
        page.setContentOffset(CGPoint(x: page.contentOffset.x, y: target), animated: true)
    }

    /// While the finger is down and the outer pan has carried past the sticky
    /// point, keep the tab bar pinned and give the leftover distance to the
    /// page.
    private func redirectOuterOverscrollToPage() {
        guard !isRedirectingOverscroll, outerScrollView.isTracking else { return }
        let maxSticky = maxStickyOffset
        let y = outerScrollView.contentOffset.y
        guard y > maxSticky + ScrollRules.epsilon else { return }
        guard let page = currentPageScrollView, page.isScrollEnabled, !page.isTracking, !page.isDragging else { return }
        let top = topRestingOffset(of: page)
        let maxPage = maxPageOffset(of: page)
        guard let targetPageY = ScrollRules.redirectedPageOffset(
            outerOffsetY: y,
            maxStickyOffset: maxSticky,
            pageOffsetY: page.contentOffset.y,
            pageTopY: top,
            pageMaxY: maxPage
        ) else { return }
        isRedirectingOverscroll = true
        pin(outerScrollView, toY: maxSticky)
        pin(page, toY: targetPageY)
        isRedirectingOverscroll = false
    }
}
