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
    /// Assigning replaces the pages and reloads the tab bar. Assigning an empty
    /// array clears the tabs and displayed page. The current index is kept when
    /// it is still valid, and clamped otherwise.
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

    /// Whether horizontal swipe gestures switch between pages.
    ///
    /// Setting this to `false` disables interactive horizontal swipes while
    /// keeping tab taps and `selectPage(at:animated:)` working.
    open var isPagingEnabled: Bool {
        get { _isPagingEnabled }
        set {
            guard _isPagingEnabled != newValue else { return }
            _isPagingEnabled = newValue
            applyPagingEnabled()
        }
    }

    /// Whether horizontally scrollable views embedded inside pages (such as
    /// carousels or compositional orthogonal sections) scroll freely and hand
    /// off to page swiping at their leading/trailing edges. Defaults to `true`.
    open var coordinatesNestedHorizontalScrollViews: Bool = true

    /// Whether tapping the currently selected tab automatically scrolls the
    /// active page to its top and expands the header. Defaults to `true`.
    open var scrollsToTopOnActiveTabTap: Bool = true

    /// Height of the header that stays pinned below the top safe area when
    /// fully collapsed. Defaults to `0` (the header collapses completely).
    open var minimumHeaderHeight: CGFloat {
        get { _minimumHeaderHeight }
        set {
            let clamped = max(0, newValue)
            guard abs(_minimumHeaderHeight - clamped) > ScrollRules.epsilon || (_minimumHeaderHeight != clamped && clamped == 0) else { return }
            _minimumHeaderHeight = clamped
            guard isViewLoaded, pageHostView.superview != nil, view.bounds.width > 0 else { return }
            handoff.stopCoast()
            applyStickyGeometry(preservingCollapse: true)
            view.setNeedsLayout()
            view.layoutIfNeeded()
            invariants.enforceInvariants()
        }
    }

    /// When `true`, pulling past the expanded resting position stretches the
    /// header view upward into the overscroll gap (hero/cover-image style).
    /// Defaults to `false`.
    open var stretchesHeaderOnPullDown: Bool = false {
        didSet {
            guard stretchesHeaderOnPullDown != oldValue else { return }
            updateHeaderStretch()
        }
    }

    /// Controls whether a partially collapsed header snaps to `.expanded` or
    /// `.collapsed` after vertical dragging or coasting finishes. Defaults to `.none`.
    open var headerSnapBehavior: HeaderSnapBehavior = .none

    // MARK: - Views

    /// The concrete outer scroll view (internal; public access goes through `scrollView`).
    let outerScrollView = StickyScrollView()
    private let contentView = UIView()
    private let headerContainer = UIView()
    private let pageHostView = UIView()
    private let pageViewController: UIPageViewController
    private lazy var emptyPlaceholderViewController: UIViewController = {
        let controller = UIViewController()
        controller.view.backgroundColor = .clear
        return controller
    }()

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
    private var resolvedMaxStickyOffset: CGFloat = 0
    private var _minimumHeaderHeight: CGFloat = 0
    private var _isPagingEnabled = true
    private var contentViewHeight: NSLayoutConstraint!
    private var headerTop: NSLayoutConstraint!
    private var headerHeight: NSLayoutConstraint!
    private var headerViewTop: NSLayoutConstraint?
    private var tabBarHeight: NSLayoutConstraint!
    private var pageHostHeight: NSLayoutConstraint!

    // MARK: - Collaborators & coordination guards

    let transitions = PageTransitionCoordinator()
    let handoff = HeaderHandoffCoordinator()
    private let observerRegistry = PageScrollObserverRegistry()
    private let invariants = ScrollInvariantCoordinator()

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
            self?.invariants.allowsOuterVerticalPan(velocity: velocity) ?? true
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
            invariants.enforceInvariants()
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

    /// Scrolls the active page to its top resting offset and expands the header.
    public func scrollToTop(animated: Bool) {
        handoff.stopCoast()
        let geometryReady = isViewLoaded && pageHostView.superview != nil && view.bounds.width > 0
        guard geometryReady else {
            setStickyState(.expanded, animated: false)
            return
        }
        requestedStickyState = nil
        let targetOuter = minOuterOffset
        let page = currentPageScrollView
        let targetPage = page.map { ScrollViewMetrics.topRestingOffset(of: $0) }
        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState]) {
                if let page, let targetPage {
                    page.contentOffset = CGPoint(x: page.contentOffset.x, y: targetPage)
                }
                self.outerScrollView.contentOffset = CGPoint(x: 0, y: targetOuter)
                self.invariants.enforceInvariants()
                self.updateHeaderStretch()
            }
        } else {
            if let page, let targetPage {
                ScrollViewMetrics.pin(page, toY: targetPage)
            }
            ScrollViewMetrics.pin(outerScrollView, toY: targetOuter)
            invariants.enforceInvariants()
            updateHeaderStretch()
        }
    }

    /// Reloads tab bar titles from `pages` while keeping the current pages,
    /// scroll positions, and selection intact.
    public func reloadTabTitles() {
        let titles = tabTitles(for: pages)
        if let underlineBar = _tabBar as? UnderlineTabBarView {
            underlineBar.updateTitlesPreservingRichItems(titles)
        } else {
            _tabBar.reloadTabs(titles: titles)
        }
        if pages.indices.contains(selectedIndex) {
            _tabBar.setSelectedIndex(selectedIndex, animated: false)
        }
    }

    /// Re-queries the active page's scroll view, attaches sticky-header
    /// observers, aligns it to the current header collapse state, and updates
    /// `scrollsToTop`.
    ///
    /// Call this if a child container tab (such as a `UIPageViewController`)
    /// swaps its visible scrollable sub-page programmatically without an
    /// interactive swipe.
    public func refreshCurrentPageScrollView() {
        guard isViewLoaded, pages.indices.contains(selectedIndex) else { return }
        let page = pages[selectedIndex]
        transitions.configureChildPagingScrollView(for: page)
        attachObserversIfPossible(for: page)
        syncIncomingPageIfNeeded(page)
        updateOuterScrollsToTop()
        invariants.enforceInvariants()
    }

    /// Scrolls the header to `state`, optionally animating.
    ///
    /// If the pager's geometry is not ready yet, the state is applied on the
    /// first layout pass.
    public func setStickyState(_ state: StickyState, animated: Bool) {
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
        applyStickyOffset(for: state, animated: animated)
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
        if animated && !UIAccessibility.isReduceMotionEnabled {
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
        invariants.enforceInvariants()
    }

    // MARK: - External configuration

    private func configurePages(_ newPages: [UIViewController]) {
        if pagesAreIdentical(_pages, newPages) { return }
        let previousPages = _pages
        let hadPreviousPages = !previousPages.isEmpty
        _pages = newPages
        if newPages.isEmpty {
            _selectedIndex = 0
            guard isViewLoaded, pageHostView.superview != nil else { return }
            handoff.stopCoast()
            handoff.resetDecelTracking()
            transitions.reset(pagingScrollView: pagingScrollView())
            invariants.resetOvershoot()
            observerRegistry.detachAll(previousPages: previousPages)
            _tabBar.reloadTabs(titles: [])
            pageViewController.setViewControllers(
                [emptyPlaceholderViewController],
                direction: .forward,
                animated: false
            )
            updateOuterScrollsToTop()
            invariants.enforceInvariants()
            return
        }
        let index = newPages.indices.contains(_selectedIndex) ? _selectedIndex : newPages.count - 1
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
            if hadPreviousPages, displayed !== page, displayed != nil {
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
        setStickyState(state, animated: false)
    }

    private func applyRequestedStickyStateIfNeeded() {
        guard let state = requestedStickyState else { return }
        requestedStickyState = nil
        setStickyState(state, animated: false)
    }

    private func applyStickyOffset(for state: StickyState, animated: Bool) {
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
        let needsMove = abs(outerScrollView.contentOffset.y - target) > ScrollRules.epsilon
        if needsMove {
            if animated && !UIAccessibility.isReduceMotionEnabled {
                UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState]) {
                    self.outerScrollView.contentOffset = CGPoint(x: 0, y: target)
                    self.invariants.enforceInvariants()
                    self.updateHeaderStretch()
                }
                return
            }
            outerScrollView.setContentOffset(CGPoint(x: 0, y: target), animated: false)
        }
        invariants.enforceInvariants()
        updateHeaderStretch()
    }

    private func setHeaderView(_ header: UIView?) {
        guard _headerView !== header else { return }
        _headerView = header
        guard headerContainer.superview != nil else { return }
        handoff.stopCoast()
        installHeaderView()
        applyStickyGeometry(preservingCollapse: true)
        invariants.enforceInvariants()
    }

    private func setTabBarView(_ tabBar: SlidePagerTabBarView) {
        guard _tabBar !== tabBar else { return }
        _tabBar = tabBar
        guard isViewLoaded, pageHostView.superview != nil else { return }
        installTabBar(tabBar)
        applyStickyGeometry(preservingCollapse: true)
        invariants.enforceInvariants()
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
        invariants.attach(
            host: ScrollInvariantCoordinator.Host(
                outerScrollView: outerScrollView,
                handoff: handoff,
                observerRegistry: observerRegistry,
                isViewLoaded: { [weak self] in self?.isViewLoaded ?? false },
                currentPageScrollView: { [weak self] in self?.currentPageScrollView },
                maxStickyOffset: { [weak self] in self?.maxStickyOffset ?? 0 },
                minOuterOffset: { [weak self] in self?.minOuterOffset ?? 0 },
                attachObserversForCurrentPage: { [weak self] scrollView in
                    self?.attachObservers(for: scrollView)
                },
                updateOuterScrollsToTop: { [weak self] in
                    self?.updateOuterScrollsToTop()
                },
                updateStickyState: { [weak self] collapse, maxSticky in
                    self?.updateStickyState(collapse: collapse, maxStickyOffset: maxSticky)
                }
            )
        )
        observerRegistry.onOffsetChange = { [weak self] scrollView, oldOffset in
            self?.invariants.handlePageScrollViewDidChange(scrollView, oldOffset: oldOffset)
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
        headerViewTop = nil
        for subview in headerContainer.subviews {
            subview.removeFromSuperview()
        }
        guard let header = _headerView else { return }
        header.translatesAutoresizingMaskIntoConstraints = false
        headerContainer.addSubview(header)
        let topConstraint = header.topAnchor.constraint(equalTo: headerContainer.topAnchor)
        headerViewTop = topConstraint
        NSLayoutConstraint.activate([
            topConstraint,
            header.bottomAnchor.constraint(equalTo: headerContainer.bottomAnchor),
            header.leadingAnchor.constraint(equalTo: headerContainer.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: headerContainer.trailingAnchor),
        ])
        updateHeaderStretch()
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
        let preserveRichItems = (tabBar as? UnderlineTabBarView).map { bar in
            bar.buttons.count == pages.count && bar.hasRichItems
        } ?? false
        if !preserveRichItems {
            tabBar.reloadTabs(titles: tabTitles(for: pages))
        }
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
                referenceView: { [weak self] in self?.view },
                currentPageScrollView: { [weak self] in self?.currentPageScrollView },
                maxStickyOffset: { [weak self] in self?.maxStickyOffset ?? 0 },
                minOuterOffset: { [weak self] in self?.minOuterOffset ?? 0 },
                onPanBegan: { [weak self] in self?.observerRegistry.collapseDrag = nil },
                onPanEnded: { [weak self] in self?.observerRegistry.collapseDrag = nil },
                onGestureFinished: { [weak self] in self?.snapHeaderIfNeeded() }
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
        let oldMax = resolvedMaxStickyOffset
        let newHeaderHeight = resolveHeaderHeight(width: width)
        let effectiveMinHeader = _headerView != nil ? min(max(0, _minimumHeaderHeight), newHeaderHeight) : 0
        let tabHeight = max(0, _tabBar.preferredHeight)
        let pageHostSize = max(0, view.bounds.height - topInset - effectiveMinHeader - tabHeight)

        let offsetBefore = outerScrollView.contentOffset.y

        headerTop.constant = topInset
        headerHeight.constant = newHeaderHeight
        tabBarHeight.constant = tabHeight
        pageHostHeight.constant = pageHostSize
        contentViewHeight.constant = topInset + newHeaderHeight + tabHeight + pageHostSize

        resolvedHeaderHeight = newHeaderHeight
        let newMax = maxStickyOffset
        resolvedMaxStickyOffset = newMax

        // Keep the pinned state stable when the collapsible range changes.
        // A zero previous range is not "pinned" — that is the first layout,
        // and treating it as pinned collapses the header before the user drags.
        if preservingCollapse, abs(oldMax - newMax) > ScrollRules.epsilon {
            let target: CGFloat
            let wasPinned = oldMax > ScrollRules.epsilon && offsetBefore >= oldMax - ScrollRules.epsilon
            if wasPinned {
                target = newMax
            } else {
                target = min(max(minOuterOffset, offsetBefore), newMax)
            }
            if abs(target - offsetBefore) > ScrollRules.epsilon {
                outerScrollView.setContentOffset(CGPoint(x: 0, y: target), animated: false)
            }
        }
        updateHeaderStretch()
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

    private var effectiveMinimumHeaderHeight: CGFloat {
        guard _headerView != nil else { return 0 }
        return min(max(0, _minimumHeaderHeight), resolvedHeaderHeight)
    }

    private var maxStickyOffset: CGFloat {
        max(0, resolvedHeaderHeight - effectiveMinimumHeaderHeight)
    }

    /// Resting top offset of `outerScrollView` (0 normally, or negative when a
    /// `UIRefreshControl` is actively refreshing).
    private var minOuterOffset: CGFloat { -outerScrollView.adjustedContentInset.top }

    private func updateHeaderStretch() {
        guard isViewLoaded, stretchesHeaderOnPullDown, _headerView != nil else {
            headerViewTop?.constant = 0
            return
        }
        let overscroll = max(0, minOuterOffset - outerScrollView.contentOffset.y)
        headerViewTop?.constant = -overscroll
    }

    private func snapHeaderIfNeeded() {
        guard case .nearest(let threshold) = headerSnapBehavior else { return }
        guard !handoff.isDriving, !handoff.isCoasting else { return }
        guard let target = ScrollRules.snapTarget(
            outerOffsetY: outerScrollView.contentOffset.y,
            maxStickyOffset: maxStickyOffset,
            minOuterOffset: minOuterOffset,
            threshold: threshold
        ) else { return }
        setStickyState(target, animated: true)
    }

    private func applyPagingEnabled() {
        pagingScrollView()?.isScrollEnabled = _isPagingEnabled
    }

    // MARK: - Page transitions

    private enum TransitionSource { case tabBar, programmatic }

    private func tabBarDidSelect(_ index: Int) {
        guard pages.indices.contains(index) else { return }
        let activeTarget = transitions.pendingTargetIndex ?? selectedIndex
        if index == activeTarget {
            delegate?.slidePager(self, didReselectTabAt: index)
            if scrollsToTopOnActiveTabTap {
                scrollToTop(animated: true)
            }
            return
        }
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
        guard let scrollView = resolvedPageScrollView(for: page) else { return }
        let headerVisible = ScrollRules.pageMustHoldTop(
            outerOffsetY: outerScrollView.contentOffset.y,
            maxStickyOffset: maxStickyOffset
        )
        if headerVisible {
            ScrollViewMetrics.pinToTopIfNeeded(scrollView)
        }
    }

    private func settleCurrentPage(to index: Int, animated: Bool, notify: Bool) {
        guard pages.indices.contains(index) else { return }
        let changed = index != _selectedIndex
        _selectedIndex = index
        invariants.resetOvershoot()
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
        invariants.enforceInvariants()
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
        return resolvedPageScrollView(for: pages[selectedIndex])
    }

    private func resolvedPageScrollView(for page: UIViewController) -> UIScrollView? {
        guard page.isViewLoaded else { return nil }
        if let scrollable = page as? SlidePagerPage {
            return scrollable.pageScrollView
        }
        if let childPVC = page as? UIPageViewController,
           let visible = childPVC.viewControllers?.first {
            return resolvedPageScrollView(for: visible)
        }
        if let embeddedPVC = page.children.compactMap({ $0 as? UIPageViewController }).first,
           let visible = embeddedPVC.viewControllers?.first {
            return resolvedPageScrollView(for: visible)
        }
        return nil
    }

    private func attachObserversIfPossible(for page: UIViewController) {
        transitions.configureChildPagingScrollView(for: page)
        guard let scrollView = resolvedPageScrollView(for: page) else { return }
        attachObservers(for: scrollView)
    }

    private func attachObservers(for scrollView: UIScrollView) {
        if scrollView === outerScrollView || scrollView === pagingScrollView() { return }
        observerRegistry.attach(to: scrollView) { [weak self] pan in
            self?.invariants.pagePanShouldBegin(for: pan) ?? true
        }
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
            transitions.installPagingPanRelay(
                on: paging,
                host: PageTransitionCoordinator.PagingHost(
                    isPagingEnabled: { [weak self] in self?.isPagingEnabled ?? true },
                    coordinatesNestedHorizontalScrollViews: { [weak self] in
                        self?.coordinatesNestedHorizontalScrollViews ?? true
                    },
                    selectedIndex: { [weak self] in self?.selectedIndex ?? 0 },
                    pageCount: { [weak self] in self?.pages.count ?? 0 },
                    onChildPageChanged: { [weak self] in
                        self?.refreshCurrentPageScrollView()
                    }
                )
            )
            transitions.observePagingScroll(on: paging) { [weak self] scrollView, oldOffsetX in
                self?.pagingScrollViewDidScroll(scrollView, oldOffsetX: oldOffsetX)
            }
            paging.isScrollEnabled = _isPagingEnabled
        }
        if pages.indices.contains(selectedIndex) {
            transitions.configureChildPagingScrollView(for: pages[selectedIndex])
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
}

// MARK: - Outer scroll view delegate

extension SlidePagerViewController: UIScrollViewDelegate {
    public func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        guard scrollView === outerScrollView else { return }
        handoff.outerScrollViewWillBeginDragging()
        observerRegistry.collapseDrag = nil
        delegate?.slidePager(self, scrollViewWillBeginDragging: scrollView)
    }

    public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        invariants.handleOuterScrollViewDidScroll(scrollView)
        if scrollView === outerScrollView {
            updateHeaderStretch()
            delegate?.slidePager(self, scrollViewDidScroll: scrollView)
        }
    }

    public func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        invariants.enforceInvariants()
        if scrollView === outerScrollView {
            updateHeaderStretch()
        }
    }

    public func scrollViewWillEndDragging(
        _ scrollView: UIScrollView,
        withVelocity velocity: CGPoint,
        targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        invariants.handleOuterScrollViewWillEndDragging(scrollView, targetContentOffset: targetContentOffset)
    }

    public func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        guard scrollView === outerScrollView else { return }
        if !decelerate {
            invariants.applyPendingOvershoot()
            snapHeaderIfNeeded()
        }
        delegate?.slidePager(self, scrollViewDidEndDragging: scrollView, willDecelerate: decelerate)
    }

    public func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard scrollView === outerScrollView else { return }
        invariants.applyPendingOvershoot()
        snapHeaderIfNeeded()
        delegate?.slidePager(self, scrollViewDidEndDecelerating: scrollView)
    }
}
