#if canImport(SwiftUI)
import SwiftUI

/// A pure SwiftUI pager with a collapsing header and a pinned tab bar.
///
/// Unlike ``SlidePagerView`` it does not host UIKit: pages are plain SwiftUI
/// content inside SwiftUI scroll views, and state flows through
/// ``SlidePagerModel`` (Observation).
///
/// ```swift
/// @State private var model = SlidePagerModel()
///
/// SlidePager(model: model, headerHeight: 220) {
///     ProfileHeader()
/// } pages: {
///     SlidePagerPageItem("Posts") { PostsList() }
///     SlidePagerPageItem("Media") { MediaGrid() }
/// }
/// ```
@available(iOS 17, *)
public struct SlidePager<Header: View>: View {
    @Bindable private var model: SlidePagerModel
    private let headerHeight: CGFloat
    private let tabBarHeight: CGFloat
    private let isPagingEnabled: Bool
    private let stretchesHeaderOnPullDown: Bool
    private let onRefresh: (@Sendable () async -> Void)?
    private let header: Header
    private let pages: [SlidePagerPageItem]

    public init(
        model: SlidePagerModel,
        headerHeight: CGFloat,
        tabBarHeight: CGFloat = 46,
        isPagingEnabled: Bool = true,
        stretchesHeaderOnPullDown: Bool = true,
        onRefresh: (@Sendable () async -> Void)? = nil,
        @ViewBuilder header: () -> Header,
        @SlidePagerPageBuilder pages: () -> [SlidePagerPageItem]
    ) {
        self.model = model
        self.headerHeight = headerHeight
        self.tabBarHeight = tabBarHeight
        self.isPagingEnabled = isPagingEnabled
        self.stretchesHeaderOnPullDown = stretchesHeaderOnPullDown
        self.onRefresh = onRefresh
        self.header = header()
        self.pages = pages()
    }

    public var body: some View {
        let pageIDs = pages.map(\.id)
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                pager(width: proxy.size.width, height: proxy.size.height)
                chrome
            }
        }
        .onAppear {
            model.syncConfiguration(headerHeight: headerHeight, pageIDs: pageIDs)
            if model.selectedID == nil { model.selectedID = pageIDs.first }
        }
        .onChange(of: headerHeight) { _, newHeight in
            model.syncConfiguration(headerHeight: newHeight, pageIDs: pageIDs)
        }
        .onChange(of: pageIDs) { _, newPageIDs in
            model.syncConfiguration(headerHeight: headerHeight, pageIDs: newPageIDs)
            if model.selectedID == nil { model.selectedID = newPageIDs.first }
        }
    }

    private func pager(width: CGFloat, height: CGFloat) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(pages, id: \.id) { page in
                    SlidePagerPageView(
                        id: page.id,
                        model: model,
                        headerHeight: headerHeight,
                        tabBarHeight: tabBarHeight,
                        viewportHeight: height,
                        onRefresh: onRefresh,
                        content: page.content
                    )
                    .frame(width: width)
                }
            }
            .pageProgressMarker()
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: horizontalSelectionBinding)
        .scrollIndicators(.hidden)
        .scrollDisabled(!isPagingEnabled)
        .trackPageProgress(pageWidth: width) { model.updateProgress($0) }
        .syncSelectionOnScrollIdle(model: model)
    }

    private var horizontalSelectionBinding: Binding<AnyHashable?> {
        Binding(
            get: { model.selectedID },
            set: { newID in
                if let newID { model.selectedID = newID }
            }
        )
    }

    /// Header and tab bar, offset by the collapse amount of the active page.
    private var chrome: some View {
        let stretch = stretchesHeaderOnPullDown ? model.pullDistance : 0
        return VStack(spacing: 0) {
            if headerHeight > 0 {
                header
                    .frame(height: headerHeight + stretch, alignment: .bottom)
                    .clipped()
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("slidepager.header")
            }
            SlidePagerNativeTabBar(model: model, pages: pages, height: tabBarHeight)
        }
        .offset(y: -model.headerOffset)
    }
}

@available(iOS 17, *)
public extension SlidePager where Header == EmptyView {
    /// A pager without a header: just the tab bar and pages.
    init(
        model: SlidePagerModel,
        tabBarHeight: CGFloat = 46,
        isPagingEnabled: Bool = true,
        onRefresh: (@Sendable () async -> Void)? = nil,
        @SlidePagerPageBuilder pages: () -> [SlidePagerPageItem]
    ) {
        self.init(
            model: model,
            headerHeight: 0,
            tabBarHeight: tabBarHeight,
            isPagingEnabled: isPagingEnabled,
            stretchesHeaderOnPullDown: false,
            onRefresh: onRefresh,
            header: { EmptyView() },
            pages: pages
        )
    }
}

/// A single page: a vertical scroll view whose top is padded by the header and
/// tab bar, kept aligned with the header while it is not the active page.
@available(iOS 17, *)
private struct SlidePagerPageView: View {
    let id: AnyHashable
    let model: SlidePagerModel
    let headerHeight: CGFloat
    let tabBarHeight: CGFloat
    let viewportHeight: CGFloat
    let onRefresh: (@Sendable () async -> Void)?
    let content: AnyView

    var body: some View {
        if #available(iOS 18, *) {
            PositionedPage(
                id: id, model: model, headerHeight: headerHeight,
                tabBarHeight: tabBarHeight, viewportHeight: viewportHeight,
                onRefresh: onRefresh, content: content
            )
        } else {
            ProxyPage(
                id: id, model: model, headerHeight: headerHeight,
                tabBarHeight: tabBarHeight, viewportHeight: viewportHeight,
                onRefresh: onRefresh, content: content
            )
        }
    }
}

@available(iOS 17, *)
private struct PageBody: View {
    let headerHeight: CGFloat
    let tabBarHeight: CGFloat
    let viewportHeight: CGFloat
    let content: AnyView
    var topID: String? = nil
    var collapsedID: String? = nil

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: max(0, headerHeight)).id(topID)
            Color.clear.frame(height: tabBarHeight).id(collapsedID)
            content
                .frame(minHeight: max(0, viewportHeight - tabBarHeight), alignment: .top)
        }
        .verticalOffsetMarker()
    }
}

@available(iOS 17, *)
@MainActor
private func performScroll(animated: Bool, _ action: () -> Void) {
    if animated {
        withAnimation(.snappy) { action() }
    } else {
        action()
    }
}

@available(iOS 17, *)
private extension View {
    @ViewBuilder
    func refreshableIfNeeded(_ action: (@Sendable () async -> Void)?) -> some View {
        if let action { refreshable { await action() } } else { self }
    }

    @ViewBuilder
    func syncSelectionOnScrollIdle(model: SlidePagerModel) -> some View {
        if #available(iOS 18, *) {
            onScrollPhaseChange { oldPhase, newPhase in
                if newPhase == .idle, oldPhase != .idle {
                    model.syncSelectionFromProgress()
                }
            }
        } else {
            self
        }
    }
}

/// iOS 18+: aligns with `ScrollPosition` for exact offsets.
@available(iOS 18, *)
private struct PositionedPage: View {
    let id: AnyHashable
    let model: SlidePagerModel
    let headerHeight: CGFloat
    let tabBarHeight: CGFloat
    let viewportHeight: CGFloat
    let onRefresh: (@Sendable () async -> Void)?
    let content: AnyView
    @State private var position = ScrollPosition(edge: .top)

    var body: some View {
        ScrollView {
            PageBody(
                headerHeight: headerHeight,
                tabBarHeight: tabBarHeight,
                viewportHeight: viewportHeight,
                content: content
            )
        }
        .scrollPosition($position)
        .trackVerticalOffset { model.pageDidScroll(id: id, y: $0) }
        .refreshableIfNeeded(onRefresh)
        .onChange(of: model.headerOffset) { align() }
        .onChange(of: model.selectedID) { align() }
        .onChange(of: model.scrollCommand) { _, command in
            handleScrollCommand(command)
        }
        .onAppear { align() }
    }

    private func align() {
        if let target = model.alignmentTarget(for: id) { position.scrollTo(y: target) }
    }

    private func handleScrollCommand(_ command: ScrollCommand?) {
        guard let command, id == model.activeID else { return }
        performScroll(animated: command.animated) {
            position.scrollTo(y: command.targetOffset)
        }
    }
}

/// iOS 17: aligns through `ScrollViewReader`, so a partially collapsed header
/// snaps inactive pages to fully expanded or fully collapsed.
@available(iOS 17, *)
private struct ProxyPage: View {
    let id: AnyHashable
    let model: SlidePagerModel
    let headerHeight: CGFloat
    let tabBarHeight: CGFloat
    let viewportHeight: CGFloat
    let onRefresh: (@Sendable () async -> Void)?
    let content: AnyView
    private let topID = "SlidePager.top"
    private let collapsedID = "SlidePager.collapsed"

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                PageBody(
                    headerHeight: headerHeight,
                    tabBarHeight: tabBarHeight,
                    viewportHeight: viewportHeight,
                    content: content,
                    topID: topID,
                    collapsedID: collapsedID
                )
            }
            .trackVerticalOffset { model.pageDidScroll(id: id, y: $0) }
            .refreshableIfNeeded(onRefresh)
            .onChange(of: model.headerOffset) { align(proxy) }
            .onChange(of: model.selectedID) { align(proxy) }
            .onChange(of: model.scrollCommand) { _, command in
                handleScrollCommand(command, proxy: proxy)
            }
            .onAppear { align(proxy) }
        }
    }

    private func align(_ proxy: ScrollViewProxy) {
        guard let target = model.alignmentTarget(for: id) else { return }
        let collapsed = target >= headerHeight / 2
        proxy.scrollTo(collapsed ? collapsedID : topID, anchor: .top)
    }

    private func handleScrollCommand(_ command: ScrollCommand?, proxy: ScrollViewProxy) {
        guard let command, id == model.activeID else { return }
        let useCollapsed = headerHeight <= ScrollRules.epsilon || command.targetOffset >= headerHeight / 2
        let targetID = useCollapsed ? collapsedID : topID
        performScroll(animated: command.animated) {
            proxy.scrollTo(targetID, anchor: .top)
        }
    }
}
#endif
