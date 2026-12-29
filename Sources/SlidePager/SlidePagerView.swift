#if canImport(SwiftUI)
import SwiftUI
import UIKit

/// A `UIHostingController` page that automatically discovers the primary
/// vertical `UIScrollView` inside its hosted SwiftUI view hierarchy so SwiftUI
/// `ScrollView` and `List` pages participate in `SlidePager` coordination.
@MainActor
@available(iOS, deprecated: 17, message: "Use SlidePager with SlidePagerModel for native SwiftUI on iOS 17+.")
public final class SlidePagerHostingPageController<Content: View>: UIHostingController<Content>, SlidePagerPage {
    public var pageScrollView: UIScrollView? {
        Self.findPrimaryScrollView(in: view)
    }

    public init(title: String? = nil, rootView: Content) {
        super.init(rootView: rootView)
        self.title = title
        view.backgroundColor = .clear
    }

    @available(*, unavailable)
    public required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Walks the hosted SwiftUI view tree breadth-first to find the primary
    /// vertically scrollable `UIScrollView` (ignoring hidden or purely horizontal scrollers).
    static func findPrimaryScrollView(in root: UIView?) -> UIScrollView? {
        guard let root else { return nil }
        var queue: [UIView] = [root]
        var fallback: UIScrollView?
        while !queue.isEmpty {
            let current = queue.removeFirst()
            guard !current.isHidden, current.alpha > 0.01 else { continue }
            if let scrollView = current as? UIScrollView {
                let canScrollVertically = scrollView.contentSize.height > scrollView.bounds.height + ScrollRules.epsilon
                let canScrollHorizontally = scrollView.contentSize.width > scrollView.bounds.width + ScrollRules.epsilon
                if canScrollVertically || !canScrollHorizontally {
                    return scrollView
                }
                if fallback == nil {
                    fallback = scrollView
                }
            }
            queue.append(contentsOf: current.subviews)
        }
        return fallback
    }
}

/// Describes a single tab page for `SlidePagerView` (either a SwiftUI `View`
/// or an existing UIKit `UIViewController`).
@MainActor
@available(iOS, deprecated: 17, message: "Use SlidePager with SlidePagerModel for native SwiftUI on iOS 17+.")
public struct SlidePagerTab {
    public let id: AnyHashable
    public let title: String
    public let item: UnderlineTabBarView.TabItem?

    let makeViewController: @MainActor () -> UIViewController
    let updateViewController: @MainActor (UIViewController) -> Void

    /// Creates a SwiftUI page tab with a plain title.
    public init<Content: View>(
        id: AnyHashable? = nil,
        _ title: String,
        @ViewBuilder content: () -> Content
    ) {
        self.id = id ?? AnyHashable(title)
        self.title = title
        self.item = nil
        let builtContent = content()
        self.makeViewController = {
            SlidePagerHostingPageController(title: title, rootView: builtContent)
        }
        self.updateViewController = { controller in
            controller.title = title
            if let hosting = controller as? SlidePagerHostingPageController<Content> {
                hosting.rootView = builtContent
            }
        }
    }

    /// Creates a SwiftUI page tab with a rich `UnderlineTabBarView.TabItem`
    /// (icon, badge, or attributed title).
    public init<Content: View>(
        id: AnyHashable,
        item: UnderlineTabBarView.TabItem,
        @ViewBuilder content: () -> Content
    ) {
        let resolvedTitle = item.attributedTitle?.string ?? item.title ?? ""
        self.id = id
        self.title = resolvedTitle
        self.item = item
        let builtContent = content()
        self.makeViewController = {
            SlidePagerHostingPageController(title: resolvedTitle, rootView: builtContent)
        }
        self.updateViewController = { controller in
            controller.title = resolvedTitle
            if let hosting = controller as? SlidePagerHostingPageController<Content> {
                hosting.rootView = builtContent
            }
        }
    }

    /// Wraps an existing UIKit `UIViewController` (optionally conforming to `SlidePagerPage`).
    public init(
        id: AnyHashable? = nil,
        title: String? = nil,
        item: UnderlineTabBarView.TabItem? = nil,
        viewController: UIViewController
    ) {
        let resolvedTitle = title ?? item?.attributedTitle?.string ?? item?.title ?? viewController.title ?? ""
        self.id = id ?? AnyHashable(ObjectIdentifier(viewController))
        self.title = resolvedTitle
        self.item = item
        if !resolvedTitle.isEmpty {
            viewController.title = resolvedTitle
        }
        self.makeViewController = { viewController }
        self.updateViewController = { controller in
            if !resolvedTitle.isEmpty {
                controller.title = resolvedTitle
            }
        }
    }
}

/// SwiftUI wrapper around `SlidePagerViewController`.
///
/// Hosts an optional SwiftUI header above a sticky tab bar and horizontally
/// swipable pages (SwiftUI views or UIKit view controllers). Existing page
/// controllers and their scroll positions are preserved across SwiftUI updates
/// using each `SlidePagerTab`'s stable `id`.
@MainActor
@available(iOS, deprecated: 17, message: "Use SlidePager with SlidePagerModel for native SwiftUI on iOS 17+.")
public struct SlidePagerView<Header: View>: UIViewControllerRepresentable {
    private let header: Header?
    private let headerHeight: CGFloat?
    private let tabs: [SlidePagerTab]
    private let selectedIndex: Binding<Int>?
    private let stickyState: Binding<StickyState>?
    private let isPagingEnabled: Bool
    private let scrollsToTopOnActiveTabTap: Bool
    private let coordinatesNestedHorizontalScrollViews: Bool
    private let minimumHeaderHeight: CGFloat
    private let stretchesHeaderOnPullDown: Bool
    private let headerSnapBehavior: HeaderSnapBehavior
    private let makeTabBar: (@MainActor () -> SlidePagerTabBarView)?
    private let configureTabBar: (@MainActor (UnderlineTabBarView) -> Void)?
    private let configurePager: (@MainActor (SlidePagerViewController) -> Void)?
    private let onSelectTab: (@MainActor (Int) -> Void)?
    private let onReselectTab: (@MainActor (Int) -> Void)?
    private let onRefresh: (@MainActor () async -> Void)?

    /// Creates a `SlidePagerView` with a SwiftUI header view.
    public init(
        headerHeight: CGFloat? = nil,
        tabs: [SlidePagerTab],
        selectedIndex: Binding<Int>? = nil,
        stickyState: Binding<StickyState>? = nil,
        isPagingEnabled: Bool = true,
        scrollsToTopOnActiveTabTap: Bool = true,
        coordinatesNestedHorizontalScrollViews: Bool = true,
        minimumHeaderHeight: CGFloat = 0,
        stretchesHeaderOnPullDown: Bool = false,
        headerSnapBehavior: HeaderSnapBehavior = .none,
        makeTabBar: (@MainActor () -> SlidePagerTabBarView)? = nil,
        configureTabBar: (@MainActor (UnderlineTabBarView) -> Void)? = nil,
        configurePager: (@MainActor (SlidePagerViewController) -> Void)? = nil,
        onSelectTab: (@MainActor (Int) -> Void)? = nil,
        onReselectTab: (@MainActor (Int) -> Void)? = nil,
        onRefresh: (@MainActor () async -> Void)? = nil,
        @ViewBuilder header: () -> Header
    ) {
        self.header = header()
        self.headerHeight = headerHeight
        self.tabs = tabs
        self.selectedIndex = selectedIndex
        self.stickyState = stickyState
        self.isPagingEnabled = isPagingEnabled
        self.scrollsToTopOnActiveTabTap = scrollsToTopOnActiveTabTap
        self.coordinatesNestedHorizontalScrollViews = coordinatesNestedHorizontalScrollViews
        self.minimumHeaderHeight = minimumHeaderHeight
        self.stretchesHeaderOnPullDown = stretchesHeaderOnPullDown
        self.headerSnapBehavior = headerSnapBehavior
        self.makeTabBar = makeTabBar
        self.configureTabBar = configureTabBar
        self.configurePager = configurePager
        self.onSelectTab = onSelectTab
        self.onReselectTab = onReselectTab
        self.onRefresh = onRefresh
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeUIViewController(context: Context) -> SlidePagerViewController {
        let pager = SlidePagerViewController()
        if let makeTabBar {
            pager.tabBarView = makeTabBar()
        }
        pager.delegate = context.coordinator
        context.coordinator.apply(parent: self, to: pager, isInitial: true)
        return pager
    }

    public func updateUIViewController(_ uiViewController: SlidePagerViewController, context: Context) {
        context.coordinator.apply(parent: self, to: uiViewController, isInitial: false)
    }

    @MainActor
    public final class Coordinator: NSObject, SlidePagerDelegate {
        private var parent: SlidePagerView<Header>
        private var headerHostingController: UIHostingController<Header>?
        private var cachedPages: [AnyHashable: UIViewController] = [:]
        private var currentTabIDs: [AnyHashable] = []
        private var lastAppliedItems: [UnderlineTabBarView.TabItem]?
        private var lastAppliedTitles: [String] = []
        private var refreshControl: UIRefreshControl?
        private var isUpdatingFromSwiftUI = false
        private var lastSyncedSelectedIndex: Int?
        private var lastSyncedStickyState: StickyState?
        private var pendingSelectedSyncTask: Task<Void, Never>?
        private var pendingStickySyncTask: Task<Void, Never>?

        init(parent: SlidePagerView<Header>) {
            self.parent = parent
        }

        func apply(parent: SlidePagerView<Header>, to pager: SlidePagerViewController, isInitial: Bool) {
            self.parent = parent
            isUpdatingFromSwiftUI = true
            defer { isUpdatingFromSwiftUI = false }

            applyHeader(parent.header, height: parent.headerHeight, to: pager)
            applyPages(parent.tabs, to: pager)

            if let bar = pager.tabBarView as? UnderlineTabBarView {
                parent.configureTabBar?(bar)
            }

            pager.isPagingEnabled = parent.isPagingEnabled
            pager.scrollsToTopOnActiveTabTap = parent.scrollsToTopOnActiveTabTap
            pager.coordinatesNestedHorizontalScrollViews = parent.coordinatesNestedHorizontalScrollViews
            pager.minimumHeaderHeight = parent.minimumHeaderHeight
            pager.stretchesHeaderOnPullDown = parent.stretchesHeaderOnPullDown
            pager.headerSnapBehavior = parent.headerSnapBehavior

            applyRefreshControl(parent.onRefresh, to: pager)

            if let selectedBinding = parent.selectedIndex {
                let target = selectedBinding.wrappedValue
                let changedFromSwiftUI = isInitial || lastSyncedSelectedIndex != target
                lastSyncedSelectedIndex = target
                if changedFromSwiftUI, pager.pages.indices.contains(target), pager.selectedIndex != target {
                    if isInitial {
                        pager.selectedIndex = target
                    } else {
                        pager.selectPage(at: target, animated: true)
                    }
                }
            } else {
                lastSyncedSelectedIndex = nil
            }

            if let stickyBinding = parent.stickyState {
                let target = stickyBinding.wrappedValue
                let changedFromSwiftUI = isInitial || lastSyncedStickyState != target
                lastSyncedStickyState = target
                if changedFromSwiftUI, pager.stickyState != target {
                    pager.setStickyState(target, animated: !isInitial)
                }
            } else {
                lastSyncedStickyState = nil
            }

            parent.configurePager?(pager)
        }

        private func applyHeader(_ header: Header?, height: CGFloat?, to pager: SlidePagerViewController) {
            guard let header else {
                if let existing = headerHostingController {
                    existing.willMove(toParent: nil)
                    pager.headerView = nil
                    existing.removeFromParent()
                    headerHostingController = nil
                } else if pager.headerView != nil {
                    pager.headerView = nil
                }
                return
            }

            if let hosting = headerHostingController {
                hosting.rootView = header
                if let height {
                    if abs(pager.currentHeaderHeight - height) > ScrollRules.epsilon {
                        pager.updateHeaderHeight(height, animated: false)
                    }
                } else {
                    hosting.view.invalidateIntrinsicContentSize()
                    pager.updateHeaderHeight(nil, animated: false)
                }
            } else {
                let hosting = UIHostingController(rootView: header)
                hosting.view.backgroundColor = .clear
                pager.addChild(hosting)
                pager.headerView = hosting.view
                hosting.didMove(toParent: pager)
                headerHostingController = hosting
                pager.updateHeaderHeight(height, animated: false)
            }
        }

        private func applyPages(_ tabs: [SlidePagerTab], to pager: SlidePagerViewController) {
            let newIDs = tabs.map(\.id)
            var nextCache: [AnyHashable: UIViewController] = [:]
            var resolvedPages: [UIViewController] = []
            resolvedPages.reserveCapacity(tabs.count)

            for tab in tabs {
                let vc: UIViewController
                if let existing = cachedPages[tab.id] {
                    tab.updateViewController(existing)
                    vc = existing
                } else {
                    vc = tab.makeViewController()
                }
                nextCache[tab.id] = vc
                resolvedPages.append(vc)
            }
            cachedPages = nextCache

            let structureChanged = newIDs != currentTabIDs
            currentTabIDs = newIDs
            if structureChanged {
                pager.pages = resolvedPages
            }

            let hasRichItems = tabs.contains { $0.item != nil }
            if hasRichItems, let underlineBar = pager.tabBarView as? UnderlineTabBarView {
                let items = tabs.map { $0.item ?? UnderlineTabBarView.TabItem(title: $0.title) }
                if structureChanged || items != lastAppliedItems {
                    lastAppliedItems = items
                    lastAppliedTitles = tabs.map(\.title)
                    underlineBar.reloadTabs(items: items)
                    if pager.pages.indices.contains(pager.selectedIndex) {
                        underlineBar.setSelectedIndex(pager.selectedIndex, animated: false)
                    }
                }
            } else {
                lastAppliedItems = nil
                let titles = tabs.map(\.title)
                if !structureChanged, titles != lastAppliedTitles {
                    pager.reloadTabTitles()
                }
                lastAppliedTitles = titles
            }
        }

        private func applyRefreshControl(
            _ onRefresh: (@MainActor () async -> Void)?,
            to pager: SlidePagerViewController
        ) {
            if onRefresh != nil {
                if refreshControl == nil {
                    let control = UIRefreshControl()
                    control.addTarget(self, action: #selector(handleRefresh(_:)), for: .valueChanged)
                    refreshControl = control
                }
                if pager.scrollView.refreshControl !== refreshControl {
                    pager.scrollView.refreshControl = refreshControl
                }
            } else if let control = refreshControl {
                control.endRefreshing()
                if pager.scrollView.refreshControl === control {
                    pager.scrollView.refreshControl = nil
                }
                refreshControl = nil
            }
        }

        @objc private func handleRefresh(_ control: UIRefreshControl) {
            guard let onRefresh = parent.onRefresh else {
                control.endRefreshing()
                return
            }
            Task { @MainActor in
                await onRefresh()
                control.endRefreshing()
            }
        }

        // MARK: - SlidePagerDelegate

        public func slidePager(_ pager: SlidePagerViewController, didSelectTabAt index: Int) {
            parent.onSelectTab?(index)
        }

        public func slidePager(_ pager: SlidePagerViewController, didReselectTabAt index: Int) {
            parent.onReselectTab?(index)
        }

        public func slidePager(_ pager: SlidePagerViewController, didTransitionToPageAt index: Int) {
            guard !isUpdatingFromSwiftUI, parent.selectedIndex != nil else {
                return
            }
            pendingSelectedSyncTask?.cancel()
            pendingSelectedSyncTask = Task { @MainActor [weak self, weak pager] in
                guard !Task.isCancelled, let self, let pager, let binding = self.parent.selectedIndex else { return }
                let latest = pager.selectedIndex
                self.lastSyncedSelectedIndex = latest
                if binding.wrappedValue != latest {
                    binding.wrappedValue = latest
                }
            }
        }

        public func slidePager(_ pager: SlidePagerViewController, didChangeStickyState state: StickyState) {
            guard !isUpdatingFromSwiftUI, parent.stickyState != nil else {
                return
            }
            pendingStickySyncTask?.cancel()
            pendingStickySyncTask = Task { @MainActor [weak self, weak pager] in
                guard !Task.isCancelled, let self, let pager, let binding = self.parent.stickyState else { return }
                let latest = pager.stickyState
                self.lastSyncedStickyState = latest
                if binding.wrappedValue != latest {
                    binding.wrappedValue = latest
                }
            }
        }
    }
}

public extension SlidePagerView where Header == EmptyView {
    /// Creates a headerless `SlidePagerView` (the tab bar pins immediately).
    init(
        tabs: [SlidePagerTab],
        selectedIndex: Binding<Int>? = nil,
        stickyState: Binding<StickyState>? = nil,
        isPagingEnabled: Bool = true,
        scrollsToTopOnActiveTabTap: Bool = true,
        coordinatesNestedHorizontalScrollViews: Bool = true,
        makeTabBar: (@MainActor () -> SlidePagerTabBarView)? = nil,
        configureTabBar: (@MainActor (UnderlineTabBarView) -> Void)? = nil,
        configurePager: (@MainActor (SlidePagerViewController) -> Void)? = nil,
        onSelectTab: (@MainActor (Int) -> Void)? = nil,
        onReselectTab: (@MainActor (Int) -> Void)? = nil,
        onRefresh: (@MainActor () async -> Void)? = nil
    ) {
        self.header = nil
        self.headerHeight = nil
        self.tabs = tabs
        self.selectedIndex = selectedIndex
        self.stickyState = stickyState
        self.isPagingEnabled = isPagingEnabled
        self.scrollsToTopOnActiveTabTap = scrollsToTopOnActiveTabTap
        self.coordinatesNestedHorizontalScrollViews = coordinatesNestedHorizontalScrollViews
        self.minimumHeaderHeight = 0
        self.stretchesHeaderOnPullDown = false
        self.headerSnapBehavior = .none
        self.makeTabBar = makeTabBar
        self.configureTabBar = configureTabBar
        self.configurePager = configurePager
        self.onSelectTab = onSelectTab
        self.onReselectTab = onReselectTab
        self.onRefresh = onRefresh
    }
}
#endif
