import UIKit
import SlidePager
import os

/// A self-contained demo of `SlidePagerViewController`.
///
/// Host it from any UIKit app:
///
///     window?.rootViewController = UINavigationController(rootViewController: DemoViewController())
///
/// or wrap it with `UIViewControllerRepresentable` in a SwiftUI app.
///
/// The Configure menu assigns the pager's `open` state from this app, which
/// lives outside the SlidePager module. The header button still animates the
/// height through `updateHeaderHeight(_:animated:)`.
public final class DemoViewController: SlidePagerViewController, SlidePagerDelegate {

    private let stateLabel = UILabel()
    // Separate label so `stateLabel.text` stays exactly "<page> · <state>" for UI tests.
    private let scrollLabel = UILabel()
    private let statePill = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    private let refreshControl = UIRefreshControl()
    private var primaryHeader: DemoHeaderView?
    private var alternateHeader: DemoHeaderView?
    private var primaryPages: [UIViewController] = []
    private var alternatePages: [UIViewController] = []
    private var showingAlternateHeader = false
    private var isHeaderRemoved = false
    private var isRefreshControlEnabled = true
    private var isRefreshingStatus = false
    private var usingAlternatePages = false
    private var tabsRestyled = false
    private var usingCustomTabBar = false
    private var scrollPhase = "idle"
    private let log = Logger(subsystem: "SlidePagerDemo", category: "SlidePagerDelegate")
    private var lastLoggedStickyName = ""
    private var lastLoggedOffsetY: CGFloat = 0
    private var outerOffsetY: CGFloat = 0
    public override init() {
        super.init()
        title = "SlidePager"
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .systemBackground

        // The demo pager itself is this view controller. Build its header, tabs,
        // and child pages here, then configure the empty pager instance.
        let primaryHeader = DemoHeaderView()
        let alternateHeader = DemoHeaderView(
            title: "Replaced header",
            subtitle: "Assigned through headerView.",
            background: UIColor.systemTeal.withAlphaComponent(0.22)
        )
        let primaryPages: [UIViewController] = [
            DemoListPage(rows: 60, title: "List", showCarousel: true),
            DemoGridPage(itemCount: 120, title: "Grid"),
            DemoShortPage(title: "Short"),
            DemoNestedPagerPage(title: "Deck"),
            DemoListPage(rows: 12, title: "List 2"),
        ]
        let alternatePages: [UIViewController] = [
            DemoListPage(rows: 8, title: "Notes"),
            DemoShortPage(title: "About"),
        ]
        self.primaryHeader = primaryHeader
        self.alternateHeader = alternateHeader
        self.primaryPages = primaryPages
        self.alternatePages = alternatePages

        let toggleHeight = { [weak self] in
            guard let self else { return }
            let midpoint = (DemoHeaderView.collapsedHeight + DemoHeaderView.expandedHeight) / 2
            let grown = self.currentHeaderHeight > midpoint
            self.updateHeaderHeight(
                grown ? DemoHeaderView.collapsedHeight : DemoHeaderView.expandedHeight,
                animated: true
            )
        }
        primaryHeader.onToggleHeight = toggleHeight
        alternateHeader.onToggleHeight = toggleHeight

        headerView = primaryHeader
        currentHeaderHeight = DemoHeaderView.expandedHeight
        tabBarView = UnderlineTabBarView(titles: titles(of: primaryPages))
        pages = primaryPages
        delegate = self

        refreshControl.addTarget(self, action: #selector(handlePullToRefresh), for: .valueChanged)
        scrollView.refreshControl = refreshControl

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "slider.horizontal.3"),
            menu: UIMenu(title: "Configure", children: [
                UIDeferredMenuElement.uncached { [weak self] completion in
                    completion(self?.configureActions() ?? [])
                },
            ])
        )
        navigationItem.rightBarButtonItem?.accessibilityLabel = "Configure"
        navigationItem.rightBarButtonItem?.accessibilityIdentifier = "demo.configureButton"

        statePill.layer.cornerRadius = 15
        statePill.clipsToBounds = true
        statePill.isUserInteractionEnabled = false
        statePill.accessibilityIdentifier = "demo.statePill"
        statePill.translatesAutoresizingMaskIntoConstraints = false

        stateLabel.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        stateLabel.textColor = .label
        stateLabel.translatesAutoresizingMaskIntoConstraints = false

        scrollLabel.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        scrollLabel.textColor = .secondaryLabel
        scrollLabel.translatesAutoresizingMaskIntoConstraints = false

        statePill.contentView.addSubview(scrollLabel)
        statePill.contentView.addSubview(stateLabel)
        view.addSubview(statePill)
        NSLayoutConstraint.activate([
            scrollLabel.topAnchor.constraint(equalTo: statePill.contentView.topAnchor, constant: 6),
            scrollLabel.leadingAnchor.constraint(equalTo: stateLabel.leadingAnchor),
            scrollLabel.trailingAnchor.constraint(equalTo: statePill.contentView.trailingAnchor, constant: -12),
            stateLabel.topAnchor.constraint(equalTo: scrollLabel.bottomAnchor, constant: 2),
            stateLabel.bottomAnchor.constraint(equalTo: statePill.contentView.bottomAnchor, constant: -6),
            stateLabel.leadingAnchor.constraint(equalTo: statePill.contentView.leadingAnchor, constant: 12),
            stateLabel.trailingAnchor.constraint(equalTo: statePill.contentView.trailingAnchor, constant: -12),
            statePill.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            statePill.trailingAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            statePill.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8),
        ])
        refreshStateLabel()
    }

    // MARK: - External configuration

    /// Menu actions assign the pager's `open` state directly from this subclass.
    private func configureActions() -> [UIMenuElement] {
        [
            UIMenu(title: "Sticky state", children: [
                stickyAction("Expanded", state: .expanded),
                stickyAction("Halfway", state: .partiallyCollapsed(progress: 0.5)),
                stickyAction("Collapsed", state: .collapsed),
            ]),
            UIMenu(title: "Header options", children: [
                UIAction(
                    title: "Stretchy header",
                    state: stretchesHeaderOnPullDown ? .on : .off
                ) { [weak self] _ in
                    self?.stretchesHeaderOnPullDown.toggle()
                },
                UIAction(
                    title: "Minimum header (60pt)",
                    state: minimumHeaderHeight > 0 ? .on : .off
                ) { [weak self] _ in
                    guard let self else { return }
                    self.minimumHeaderHeight = self.minimumHeaderHeight > 0 ? 0 : 60
                },
                UIAction(
                    title: "Snap header",
                    state: headerSnapBehavior != .none ? .on : .off
                ) { [weak self] _ in
                    guard let self else { return }
                    self.headerSnapBehavior = self.headerSnapBehavior == .none ? .nearest() : .none
                },
            ]),
            UIMenu(title: "Select page", children: selectPageActions()),
            UIAction(title: "Scroll to top") { [weak self] _ in
                self?.scrollToTop(animated: true)
            },
            UIAction(title: isPagingEnabled ? "Disable swipe paging" : "Enable swipe paging") { [weak self] _ in
                self?.isPagingEnabled.toggle()
            },
            UIAction(title: usingAlternatePages ? "Restore pages" : "Replace pages") { [weak self] _ in
                self?.togglePages()
            },
            UIAction(title: showingAlternateHeader ? "Restore header" : "Replace header") { [weak self] _ in
                self?.toggleHeader()
            },
            UIAction(title: isHeaderRemoved ? "Show header" : "Remove header") { [weak self] _ in
                self?.toggleHeaderVisibility()
            },
            UIAction(title: "Set header height") { [weak self] _ in
                self?.assignHeaderHeight()
            },
            UIAction(title: isRefreshControlEnabled ? "Disable pull-to-refresh" : "Enable pull-to-refresh") { [weak self] _ in
                self?.toggleRefreshControl()
            },
            UIAction(title: tabsRestyled ? "Restore tab style" : "Restyle tabs") { [weak self] _ in
                self?.toggleTabStyle()
            },
            UIAction(title: usingCustomTabBar ? "Restore tab bar" : "Swap tab bar") { [weak self] _ in
                self?.toggleTabBar()
            },
        ]
    }

    private func stickyAction(_ title: String, state: StickyState) -> UIAction {
        UIAction(title: title, state: stickyMatches(state) ? .on : .off) { [weak self] _ in
            self?.setStickyState(state, animated: true)
        }
    }

    private func stickyMatches(_ state: StickyState) -> Bool {
        switch (stickyState, state) {
        case (.expanded, .expanded), (.collapsed, .collapsed):
            return true
        case (.partiallyCollapsed(let progress), .partiallyCollapsed(let target)):
            return abs(progress - target) < 0.05
        default:
            return false
        }
    }

    private func selectPageActions() -> [UIAction] {
        pages.enumerated().map { index, page in
            UIAction(
                title: page.title ?? "Tab \(index + 1)",
                state: selectedIndex == index ? .on : .off
            ) { [weak self] _ in
                self?.selectedIndex = index
            }
        }
    }

    private func togglePages() {
        usingAlternatePages.toggle()
        pages = usingAlternatePages ? alternatePages : primaryPages
        refreshStateLabel()
    }

    private func toggleHeader() {
        guard let primaryHeader, let alternateHeader else { return }
        isHeaderRemoved = false
        showingAlternateHeader.toggle()
        headerView = showingAlternateHeader ? alternateHeader : primaryHeader
    }

    private func toggleHeaderVisibility() {
        isHeaderRemoved.toggle()
        if isHeaderRemoved {
            headerView = nil
        } else {
            headerView = showingAlternateHeader ? alternateHeader : primaryHeader
        }
        refreshStateLabel()
    }

    private func toggleRefreshControl() {
        isRefreshControlEnabled.toggle()
        if isRefreshControlEnabled {
            scrollView.refreshControl = refreshControl
        } else {
            refreshControl.endRefreshing()
            scrollView.refreshControl = nil
        }
    }

    @objc private func handlePullToRefresh() {
        isRefreshingStatus = true
        refreshStateLabel()
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard let self else { return }
            self.refreshControl.endRefreshing()
            self.isRefreshingStatus = false
            self.refreshStateLabel()
        }
    }

    private func assignHeaderHeight() {
        let midpoint = (DemoHeaderView.collapsedHeight + DemoHeaderView.expandedHeight) / 2
        let grown = currentHeaderHeight > midpoint
        currentHeaderHeight = grown ? DemoHeaderView.collapsedHeight : DemoHeaderView.expandedHeight
    }

    private func toggleTabStyle() {
        tabsRestyled.toggle()
        applyTabStyle()
    }

    private func applyTabStyle() {
        guard let bar = tabBarView as? UnderlineTabBarView else { return }
        bar.underlineColor = tabsRestyled ? .systemPink : .systemBlue
        bar.underlineWidth = tabsRestyled ? .content(padding: 4) : .automatic
        bar.titleFont = tabsRestyled
            ? .systemFont(ofSize: 17, weight: .bold)
            : .systemFont(ofSize: 15, weight: .semibold)
        bar.tabTitleColor = tabsRestyled ? .systemOrange : .secondaryLabel
        bar.selectedTabTitleColor = tabsRestyled ? .systemPink : .label
        bar.distribution = tabsRestyled ? .fillEqually : .leading
        bar.setBadge(tabsRestyled ? "3" : nil, at: 0)
    }

    private func toggleTabBar() {
        usingCustomTabBar.toggle()
        let pageTitles = titles(of: pages)
        let bar: UnderlineTabBarView
        if usingCustomTabBar {
            let items = pageTitles.enumerated().map { index, title in
                UnderlineTabBarView.TabItem(
                    title: title,
                    image: index == 0 ? UIImage(systemName: "list.bullet") : nil,
                    badge: tabsRestyled && index == 0 ? "3" : nil
                )
            }
            bar = DemoTabBar(items: items)
        } else {
            bar = UnderlineTabBarView(titles: pageTitles)
        }
        tabBarView = bar
        applyTabStyle()
    }

    private func titles(of pages: [UIViewController]) -> [String] {
        pages.enumerated().map { index, page in
            page.title ?? "Tab \(index + 1)"
        }
    }

    private func refreshStateLabel() {
        let title = pages.indices.contains(selectedIndex)
            ? (pages[selectedIndex].title ?? "Tab")
            : "—"
        let suffix = isRefreshingStatus ? " · Refreshing…" : ""
        stateLabel.text = "\(title) · \(stickyState)\(suffix)"
        scrollLabel.text = "outer y=\(Int(outerOffsetY)) · \(scrollPhase)"
    }

    // MARK: - SlidePagerDelegate

    public func slidePager(_ pager: SlidePagerViewController, didSelectTabAt index: Int) {
        log.info("didSelectTabAt index=\(index)")
    }

    public func slidePager(_ pager: SlidePagerViewController, didReselectTabAt index: Int) {
        log.info("didReselectTabAt index=\(index)")
    }

    public func slidePager(_ pager: SlidePagerViewController, didChangeStickyState state: StickyState) {
        // Fires continuously while collapsing; only log when the case changes.
        let name = Self.stickyName(state)
        if name != lastLoggedStickyName {
            lastLoggedStickyName = name
            log.info("didChangeStickyState -> \(name)")
        }
        refreshStateLabel()
    }

    public func slidePager(_ pager: SlidePagerViewController, didTransitionToPageAt index: Int) {
        log.info("didTransitionToPageAt index=\(index) title=\(pager.pages[index].title ?? "-")")
        refreshStateLabel()
    }

    // Outer vertical scroll view events forwarded by the pager.

    public func slidePager(_ pager: SlidePagerViewController, scrollViewDidScroll scrollView: UIScrollView) {
        outerOffsetY = scrollView.contentOffset.y
        // Throttled: log once the offset has moved 20pt since the last line.
        if abs(outerOffsetY - lastLoggedOffsetY) >= 20 {
            lastLoggedOffsetY = outerOffsetY
            log.debug("scrollViewDidScroll y=\(Int(self.outerOffsetY))")
        }
        refreshStateLabel()
    }

    public func slidePager(_ pager: SlidePagerViewController, scrollViewWillBeginDragging scrollView: UIScrollView) {
        scrollPhase = "dragging"
        log.info("scrollViewWillBeginDragging y=\(Int(scrollView.contentOffset.y))")
        refreshStateLabel()
    }

    public func slidePager(
        _ pager: SlidePagerViewController,
        scrollViewDidEndDragging scrollView: UIScrollView,
        willDecelerate decelerate: Bool
    ) {
        scrollPhase = decelerate ? "decelerating" : "idle"
        log.info("scrollViewDidEndDragging y=\(Int(scrollView.contentOffset.y)) willDecelerate=\(decelerate)")
        refreshStateLabel()
    }

    public func slidePager(_ pager: SlidePagerViewController, scrollViewDidEndDecelerating scrollView: UIScrollView) {
        scrollPhase = "idle"
        log.info("scrollViewDidEndDecelerating y=\(Int(scrollView.contentOffset.y))")
        refreshStateLabel()
    }

    private static func stickyName(_ state: StickyState) -> String {
        switch state {
        case .expanded: "expanded"
        case .collapsed: "collapsed"
        case .partiallyCollapsed: "partiallyCollapsed"
        }
    }
}

/// An `open` subclass from the demo app. Its height is reserved by the pager
/// because `preferredHeight` can be overridden outside the module.
private final class DemoTabBar: UnderlineTabBarView {
    override var preferredHeight: CGFloat { 58 }

    override init(titles: [String], distribution: Distribution = .leading) {
        super.init(titles: titles, distribution: distribution)
        underlineColor = .systemTeal
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }
}

// MARK: - Demo header

final class DemoHeaderView: UIView {
    static let expandedHeight: CGFloat = 230
    static let collapsedHeight: CGFloat = 140

    var onToggleHeight: (() -> Void)?

    init(
        title: String = "SlidePager",
        subtitle: String = "Scroll, swipe, tap tabs, or open Configure.",
        buttonTitle: String = "Toggle header size",
        background: UIColor = UIColor.systemIndigo.withAlphaComponent(0.15)
    ) {
        super.init(frame: .zero)
        backgroundColor = background

        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = .systemFont(ofSize: 34, weight: .bold)

        let subtitleLabel = UILabel()
        subtitleLabel.text = subtitle
        subtitleLabel.font = .systemFont(ofSize: 15)
        subtitleLabel.textColor = .secondaryLabel
        subtitleLabel.numberOfLines = 0

        let button = UIButton(type: .system)
        button.setTitle(buttonTitle, for: .normal)
        button.accessibilityIdentifier = "demo.toggleHeaderSize"
        button.addTarget(self, action: #selector(toggleTapped), for: .touchUpInside)

        for subview in [titleLabel, subtitleLabel, button] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            addSubview(subview)
        }
        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 16),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -20),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 6),
            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -20),
            button.topAnchor.constraint(equalTo: subtitleLabel.bottomAnchor, constant: 12),
            button.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    @objc private func toggleTapped() {
        onToggleHeight?()
    }
}

// MARK: - Demo pages

/// A table page: the classic case for sticky coordination.
final class DemoListPage: UIViewController, SlidePagerPage, UITableViewDataSource {
    let tableView = UITableView()
    private let rows: Int
    private let showCarousel: Bool
    private var carouselView: DemoHorizontalCarouselView?

    var pageScrollView: UIScrollView? { tableView }

    init(rows: Int, title: String, showCarousel: Bool = false) {
        self.rows = rows
        self.showCarousel = showCarousel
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
        tableView.dataSource = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")

        if showCarousel {
            let carousel = DemoHorizontalCarouselView(frame: CGRect(x: 0, y: 0, width: 390, height: 108))
            carouselView = carousel
            tableView.tableHeaderView = carousel
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if let carouselView, abs(carouselView.frame.width - tableView.bounds.width) > 0.5, tableView.bounds.width > 0 {
            carouselView.frame = CGRect(x: 0, y: 0, width: tableView.bounds.width, height: 108)
            tableView.tableHeaderView = carouselView
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        rows
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        var configuration = cell.defaultContentConfiguration()
        configuration.text = "Row \(indexPath.row + 1)"
        configuration.secondaryText = "Keeps its own scroll position"
        cell.contentConfiguration = configuration
        cell.accessoryType = .disclosureIndicator
        return cell
    }
}

/// Horizontal card carousel embedded inside `DemoListPage` to exercise
/// nested horizontal scroll coordination alongside outer page swiping.
private final class DemoHorizontalCarouselView: UIView, UICollectionViewDataSource {
    private let collectionView: UICollectionView
    private let palette: [UIColor] = [
        .systemIndigo, .systemTeal, .systemOrange, .systemPink,
        .systemBlue, .systemGreen, .systemPurple, .systemMint,
    ]

    override init(frame: CGRect) {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = CGSize(width: 132, height: 80)
        layout.minimumLineSpacing = 12
        layout.sectionInset = UIEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: frame)

        collectionView.backgroundColor = .clear
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.scrollsToTop = false
        collectionView.accessibilityIdentifier = "demo.carousel"
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.dataSource = self
        collectionView.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "card")
        addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: bottomAnchor),
            collectionView.leadingAnchor.constraint(equalTo: leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        palette.count
    }

    func collectionView(
        _ collectionView: UICollectionView,
        cellForItemAt indexPath: IndexPath
    ) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "card", for: indexPath)
        cell.contentView.subviews.forEach { $0.removeFromSuperview() }
        cell.contentView.backgroundColor = palette[indexPath.item % palette.count].withAlphaComponent(0.22)
        cell.contentView.layer.cornerRadius = 12
        cell.contentView.clipsToBounds = true

        let label = UILabel()
        label.text = "Card \(indexPath.item + 1)"
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.textColor = .label
        label.translatesAutoresizingMaskIntoConstraints = false
        cell.contentView.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: cell.contentView.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: cell.contentView.centerYAnchor),
        ])
        return cell
    }
}

/// A collection page: same coordination, different scroll view kind.
final class DemoGridPage: UIViewController, SlidePagerPage, UICollectionViewDataSource {
    let collectionView: UICollectionView
    private let itemCount: Int
    private let palette: [UIColor] = [
        .systemBlue, .systemTeal, .systemIndigo,
        .systemOrange, .systemPink, .systemGreen,
    ]

    var pageScrollView: UIScrollView? { collectionView }

    init(itemCount: Int, title: String) {
        self.itemCount = itemCount
        let item = NSCollectionLayoutItem(layoutSize: NSCollectionLayoutSize(
            widthDimension: .fractionalWidth(1.0 / 3.0),
            heightDimension: .fractionalHeight(1.0)
        ))
        item.contentInsets = NSDirectionalEdgeInsets(top: 2, leading: 2, bottom: 2, trailing: 2)
        let group = NSCollectionLayoutGroup.horizontal(
            layoutSize: NSCollectionLayoutSize(
                widthDimension: .fractionalWidth(1.0),
                heightDimension: .fractionalWidth(1.0 / 3.0)
            ),
            subitems: [item]
        )
        let layout = UICollectionViewCompositionalLayout(section: NSCollectionLayoutSection(group: group))
        self.collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(nibName: nil, bundle: nil)
        self.title = title
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        collectionView.dataSource = self
        collectionView.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "cell")
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        itemCount
    }

    func collectionView(
        _ collectionView: UICollectionView,
        cellForItemAt indexPath: IndexPath
    ) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "cell", for: indexPath)
        cell.backgroundColor = palette[indexPath.item % palette.count]
        cell.layer.cornerRadius = 8
        cell.clipsToBounds = true
        return cell
    }
}

/// A page with no scroll view at all: the header still collapses (drag up
/// anywhere), it just never hands off to a page.
final class DemoShortPage: UIViewController {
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
        view.backgroundColor = .secondarySystemBackground

        let label = UILabel()
        label.text = """
            This page cannot scroll.

            Swipe up here anyway — the header still collapses, because \
            the outer scroll view always allows it.
            Swipe down to bring the header back.
            """
        label.numberOfLines = 0
        label.font = .systemFont(ofSize: 17, weight: .medium)
        label.textColor = .secondaryLabel
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
            label.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
    }
}

/// A horizontal `UIPageViewController` hosted directly as a child tab.
/// Horizontal swipes navigate its inner sub-pages first and hand off to the
/// outer `SlidePagerViewController` at the first and last sub-pages.
final class DemoNestedPagerPage: UIPageViewController,
    UIPageViewControllerDataSource,
    UIPageViewControllerDelegate,
    SlidePagerNestedPaging
{
    private let subpages: [UIViewController]
    private var currentSubpageIndex = 0

    var canNavigateBackward: Bool { currentSubpageIndex > 0 }
    var canNavigateForward: Bool { currentSubpageIndex < subpages.count - 1 }

    init(title: String) {
        self.subpages = [
            DemoDeckSubpage(index: 1, total: 3, rows: 30, tint: .systemIndigo),
            DemoDeckSubpage(index: 2, total: 3, rows: 30, tint: .systemTeal),
            DemoDeckSubpage(index: 3, total: 3, rows: 0, tint: .systemOrange),
        ]
        super.init(transitionStyle: .scroll, navigationOrientation: .horizontal)
        self.title = title
        dataSource = self
        delegate = self
        setViewControllers([subpages[0]], direction: .forward, animated: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func pageViewController(
        _ pageViewController: UIPageViewController,
        viewControllerBefore viewController: UIViewController
    ) -> UIViewController? {
        guard let index = subpages.firstIndex(of: viewController), index > 0 else { return nil }
        return subpages[index - 1]
    }

    func pageViewController(
        _ pageViewController: UIPageViewController,
        viewControllerAfter viewController: UIViewController
    ) -> UIViewController? {
        guard let index = subpages.firstIndex(of: viewController), index < subpages.count - 1 else { return nil }
        return subpages[index + 1]
    }

    func pageViewController(
        _ pageViewController: UIPageViewController,
        didFinishAnimating finished: Bool,
        previousViewControllers: [UIViewController],
        transitionCompleted completed: Bool
    ) {
        guard completed,
              let visible = viewControllers?.first,
              let index = subpages.firstIndex(of: visible)
        else { return }
        currentSubpageIndex = index
    }
}

private final class DemoDeckSubpage: UIViewController, SlidePagerPage, UITableViewDataSource {
    private let index: Int
    private let total: Int
    private let rows: Int
    private let tint: UIColor
    private var tableView: UITableView?

    var pageScrollView: UIScrollView? { tableView }

    init(index: Int, total: Int, rows: Int, tint: UIColor) {
        self.index = index
        self.total = total
        self.rows = rows
        self.tint = tint
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = tint.withAlphaComponent(0.1)

        let banner = UILabel()
        banner.text = "Deck \(index) of \(total)"
        banner.font = .systemFont(ofSize: 16, weight: .semibold)
        banner.textAlignment = .center
        banner.textColor = tint
        banner.backgroundColor = tint.withAlphaComponent(0.14)
        banner.accessibilityIdentifier = "demo.deckLabel"
        banner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(banner)

        NSLayoutConstraint.activate([
            banner.topAnchor.constraint(equalTo: view.topAnchor),
            banner.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            banner.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            banner.heightAnchor.constraint(equalToConstant: 44),
        ])

        if rows > 0 {
            let table = UITableView()
            table.backgroundColor = .clear
            table.dataSource = self
            table.register(UITableViewCell.self, forCellReuseIdentifier: "deckCell")
            table.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(table)
            NSLayoutConstraint.activate([
                table.topAnchor.constraint(equalTo: banner.bottomAnchor),
                table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            ])
            tableView = table
        } else {
            let info = UILabel()
            info.text = "Static sub-page \(index) of \(total).\nSwipe left to advance to the next parent tab."
            info.numberOfLines = 0
            info.textAlignment = .center
            info.font = .systemFont(ofSize: 16, weight: .medium)
            info.textColor = .secondaryLabel
            info.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(info)
            NSLayoutConstraint.activate([
                info.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
                info.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32),
                info.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            ])
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        rows
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "deckCell", for: indexPath)
        var config = cell.defaultContentConfiguration()
        config.text = "Deck \(index) · Row \(indexPath.row + 1)"
        cell.contentConfiguration = config
        cell.backgroundColor = .clear
        return cell
    }
}
