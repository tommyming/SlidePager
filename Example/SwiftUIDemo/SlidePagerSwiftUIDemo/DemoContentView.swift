import SlidePager
import SwiftUI

struct DemoContentView: View {
    private static let expandedHeaderHeight: CGFloat = 230
    private static let collapsedHeaderHeight: CGFloat = 140

    @State private var model = SlidePagerModel()
    @State private var headerHeight: CGFloat = Self.expandedHeaderHeight
    @State private var isPagingEnabled = true
    @State private var stretchesHeaderOnPullDown = true
    @State private var showingAlternateHeader = false
    @State private var isHeaderRemoved = false
    @State private var usingAlternatePages = false
    @State private var usingRichTabs = false
    @State private var isRefreshControlEnabled = true
    @State private var isRefreshingStatus = false

    private var activeHeaderHeight: CGFloat {
        isHeaderRemoved ? 0 : headerHeight
    }

    private var activePageTitles: [String] {
        usingAlternatePages ? ["Notes", "About"] : ["List", "Grid", "Short", "List 2"]
    }

    private var activeTitle: String {
        let titles = activePageTitles
        let index = model.selectedIndex
        return titles.indices.contains(index) ? titles[index] : "—"
    }

    private var refreshAction: (@MainActor @Sendable () async -> Void)? {
        guard isRefreshControlEnabled else { return nil }
        return { await handlePullToRefresh() }
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            SlidePager(
                model: model,
                headerHeight: activeHeaderHeight,
                isPagingEnabled: isPagingEnabled,
                stretchesHeaderOnPullDown: stretchesHeaderOnPullDown,
                onRefresh: refreshAction
            ) {
                headerContent
            } pages: {
                if usingAlternatePages {
                    SlidePagerPageItem("Notes") {
                        DemoListPageView(rows: 8, showCarousel: false)
                    }
                    SlidePagerPageItem("About") {
                        DemoShortPageView()
                    }
                } else if usingRichTabs {
                    SlidePagerPageItem(
                        id: "List",
                        item: UnderlineTabBarView.TabItem(
                            title: "List",
                            image: UIImage(systemName: "list.bullet"),
                            badge: "3"
                        )
                    ) {
                        DemoListPageView(rows: 60, showCarousel: true)
                    }
                    SlidePagerPageItem(
                        id: "Grid",
                        item: UnderlineTabBarView.TabItem(
                            attributedTitle: NSAttributedString(
                                string: "Grid",
                                attributes: [.foregroundColor: UIColor.systemIndigo]
                            ),
                            image: UIImage(systemName: "square.grid.2x2")
                        )
                    ) {
                        DemoGridPageView(itemCount: 120)
                    }
                    SlidePagerPageItem("Short") {
                        DemoShortPageView()
                    }
                    SlidePagerPageItem("List 2") {
                        DemoListPageView(rows: 12, showCarousel: false)
                    }
                } else {
                    SlidePagerPageItem("List") {
                        DemoListPageView(rows: 60, showCarousel: true)
                    }
                    SlidePagerPageItem("Grid") {
                        DemoGridPageView(itemCount: 120)
                    }
                    SlidePagerPageItem("Short") {
                        DemoShortPageView()
                    }
                    SlidePagerPageItem("List 2") {
                        DemoListPageView(rows: 12, showCarousel: false)
                    }
                }
            }

            statePill
        }
        .navigationTitle("SlidePager")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                configureMenu
            }
        }
    }

    // MARK: - Header

    private var headerContent: some View {
        DemoHeaderView(
            title: showingAlternateHeader ? "Replaced header" : "SlidePager",
            subtitle: showingAlternateHeader
                ? "Assigned through header replacement."
                : "Scroll, swipe, tap tabs, or open Configure.",
            background: showingAlternateHeader
                ? Color.teal.opacity(0.22)
                : Color.indigo.opacity(0.15),
            onToggleHeight: toggleHeaderHeight
        )
    }

    private func toggleHeaderHeight() {
        let midpoint = (Self.collapsedHeaderHeight + Self.expandedHeaderHeight) / 2
        let grown = headerHeight > midpoint
        withAnimation(.snappy) {
            headerHeight = grown ? Self.collapsedHeaderHeight : Self.expandedHeaderHeight
        }
    }

    // MARK: - Configure Menu

    private var configureMenu: some View {
        Menu {
            Menu("Sticky state") {
                stickyAction("Expanded", state: .expanded)
                stickyAction("Halfway", state: .partiallyCollapsed(progress: 0.5))
                stickyAction("Collapsed", state: .collapsed)
            }

            Menu("Header options") {
                Toggle("Stretchy header", isOn: $stretchesHeaderOnPullDown)
            }

            Menu("Select page") {
                ForEach(activePageTitles, id: \.self) { title in
                    Button {
                        model.select(title, animated: true)
                    } label: {
                        if activeTitle == title {
                            Label(title, systemImage: "checkmark")
                        } else {
                            Text(title)
                        }
                    }
                }
            }

            Button("Scroll to top") {
                model.scrollToTop(animated: true)
            }

            Button(isPagingEnabled ? "Disable swipe paging" : "Enable swipe paging") {
                isPagingEnabled.toggle()
            }

            Button(usingAlternatePages ? "Restore pages" : "Replace pages") {
                usingAlternatePages.toggle()
            }

            Button(usingRichTabs ? "Plain tabs" : "Rich tabs (icons & badges)") {
                usingAlternatePages = false
                usingRichTabs.toggle()
            }

            Button(showingAlternateHeader ? "Restore header" : "Replace header") {
                isHeaderRemoved = false
                showingAlternateHeader.toggle()
            }

            Button(isHeaderRemoved ? "Show header" : "Remove header") {
                isHeaderRemoved.toggle()
            }

            Button(isRefreshControlEnabled ? "Disable pull-to-refresh" : "Enable pull-to-refresh") {
                isRefreshControlEnabled.toggle()
            }
        } label: {
            Label("Configure", systemImage: "slider.horizontal.3")
        }
        .accessibilityIdentifier("demo.configureButton")
    }

    private func stickyAction(_ title: String, state: StickyState) -> some View {
        Button {
            model.setStickyState(state, animated: true)
        } label: {
            if stickyMatches(state) {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }

    private func stickyMatches(_ state: StickyState) -> Bool {
        switch (model.stickyState, state) {
        case (.expanded, .expanded), (.collapsed, .collapsed):
            return true
        case (.partiallyCollapsed(let progress), .partiallyCollapsed(let target)):
            return abs(progress - target) < 0.05
        default:
            return false
        }
    }

    // MARK: - State Pill

    private var statePill: some View {
        let refreshSuffix = (isRefreshingStatus || model.isRefreshing) ? " · Refreshing…" : ""
        return VStack(alignment: .leading, spacing: 2) {
            Text("header y=\(Int(model.headerOffset)) · progress=\(String(format: "%.2f", model.pageProgress))")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)

            Text("\(activeTitle) · \(String(describing: model.stickyState))\(refreshSuffix)")
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .allowsHitTesting(false)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("demo.statePill")
        .padding(.leading, 12)
        .padding(.bottom, 8)
    }

    // MARK: - Pull to Refresh

    @MainActor
    private func handlePullToRefresh() async {
        isRefreshingStatus = true
        try? await Task.sleep(for: .milliseconds(600))
        isRefreshingStatus = false
    }
}

// MARK: - Demo Header

private struct DemoHeaderView: View {
    let title: String
    let subtitle: String
    let background: Color
    let onToggleHeight: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 34, weight: .bold))

            Text(subtitle)
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
                .padding(.top, 6)

            Button("Toggle header size", action: onToggleHeight)
                .padding(.top, 12)
                .accessibilityIdentifier("demo.toggleHeaderSize")

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(background)
    }
}

// MARK: - Demo Pages

private struct DemoListPageView: View {
    let rows: Int
    let showCarousel: Bool

    var body: some View {
        LazyVStack(spacing: 0) {
            if showCarousel {
                DemoHorizontalCarouselView()
            }
            ForEach(1...rows, id: \.self) { row in
                VStack(spacing: 0) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Row \(row)")
                                .font(.body)
                            Text("Keeps its own scroll position")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)

                    Divider()
                        .padding(.leading, 16)
                }
            }
        }
    }
}

private struct DemoHorizontalCarouselView: View {
    private let palette: [Color] = [
        .indigo, .teal, .orange, .pink,
        .blue, .green, .purple, .mint,
    ]

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 12) {
                ForEach(Array(palette.enumerated()), id: \.offset) { index, color in
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(color.opacity(0.22))
                        .frame(width: 132, height: 80)
                        .overlay {
                            Text("Card \(index + 1)")
                                .font(.system(size: 14, weight: .semibold))
                        }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
        .frame(height: 108)
        .accessibilityIdentifier("demo.carousel")
    }
}

private struct DemoGridPageView: View {
    let itemCount: Int

    private let palette: [Color] = [
        .blue, .teal, .indigo,
        .orange, .pink, .green,
    ]

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 3)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 4) {
            ForEach(0..<itemCount, id: \.self) { index in
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(palette[index % palette.count])
                    .aspectRatio(1, contentMode: .fit)
            }
        }
        .padding(4)
    }
}

private struct DemoShortPageView: View {
    var body: some View {
        VStack {
            Spacer(minLength: 0)
            Text(
                """
                This page cannot scroll.

                Swipe up here anyway — the header still collapses, because \
                the outer scroll view always allows it.
                Swipe down to bring the header back.
                """
            )
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 32)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .containerRelativeFrame(.vertical) { length, _ in
            max(0, length - 46)
        }
        .background(Color(.secondarySystemBackground))
    }
}
