import CoreGraphics
import Testing
@testable import SlidePager

@MainActor
struct SlidePagerModelTests {
    @available(iOS 17, *)
    private func makeModel(
        headerHeight: CGFloat = 200,
        pageIDs: [AnyHashable] = ["a", "b"]
    ) -> SlidePagerModel {
        let model = SlidePagerModel()
        model.syncConfiguration(headerHeight: headerHeight, pageIDs: pageIDs)
        return model
    }

    @Test func activePageDrivesHeaderOffsetAndStickyState() {
        guard #available(iOS 17, *) else { return }
        let model = makeModel()
        model.pageDidScroll(id: "a", y: 100)
        #expect(model.headerOffset == 100)
        #expect(model.stickyState == .partiallyCollapsed(progress: 0.5))
        model.pageDidScroll(id: "a", y: 500)
        #expect(model.headerOffset == 200)
        #expect(model.stickyState == .collapsed)
        model.pageDidScroll(id: "a", y: 0)
        #expect(model.stickyState == .expanded)
    }

    @Test func pullPastTopReportsPullDistanceWithoutCollapsing() {
        guard #available(iOS 17, *) else { return }
        let model = makeModel()
        model.pageDidScroll(id: "a", y: -40)
        #expect(model.headerOffset == 0)
        #expect(model.pullDistance == 40)
    }

    @Test func inactivePageDoesNotMoveHeader() {
        guard #available(iOS 17, *) else { return }
        let model = makeModel()
        model.pageDidScroll(id: "b", y: 150)
        #expect(model.headerOffset == 0)
    }

    @Test func inactivePageAlignsToPartialHeader() {
        guard #available(iOS 17, *) else { return }
        let model = makeModel()
        model.pageDidScroll(id: "a", y: 80)
        #expect(model.alignmentTarget(for: "b") == 80)
        model.pageDidScroll(id: "b", y: 80)
        #expect(model.alignmentTarget(for: "b") == nil)
        #expect(model.alignmentTarget(for: "a") == nil)
    }

    @Test func inactivePageKeepsDeeperOffsetWhenHeaderCollapsed() {
        guard #available(iOS 17, *) else { return }
        let model = makeModel()
        model.pageDidScroll(id: "a", y: 300)
        model.pageDidScroll(id: "b", y: 500)
        #expect(model.alignmentTarget(for: "b") == nil)
        model.pageDidScroll(id: "b", y: 50)
        #expect(model.alignmentTarget(for: "b") == 200)
    }

    @Test func selectingAPageChangesActivePage() {
        guard #available(iOS 17, *) else { return }
        let model = makeModel()
        #expect(model.selectedIndex == 0)
        model.select("b", animated: false)
        #expect(model.selectedIndex == 1)
        model.pageDidScroll(id: "b", y: 60)
        #expect(model.headerOffset == 60)
    }

    @Test func scrollToTopIssuesCommandWithUniqueID() {
        guard #available(iOS 17, *) else { return }
        let model = makeModel()
        #expect(model.scrollCommand == nil)

        model.scrollToTop()
        let first = model.scrollCommand
        #expect(first?.targetOffset == 0)
        #expect(first?.animated == true)

        model.scrollToTop(animated: false)
        let second = model.scrollCommand
        #expect(second?.targetOffset == 0)
        #expect(second?.animated == false)
        #expect(second?.id != first?.id)
    }

    @Test func setStickyStateComputesTargetOffsetFromHeaderHeight() {
        guard #available(iOS 17, *) else { return }
        let model = makeModel(headerHeight: 200)

        model.setStickyState(.collapsed)
        #expect(model.scrollCommand?.targetOffset == 200)
        #expect(model.scrollCommand?.animated == true)

        model.setStickyState(.partiallyCollapsed(progress: 0.4), animated: false)
        #expect(model.scrollCommand?.targetOffset == 80)
        #expect(model.scrollCommand?.animated == false)

        model.setStickyState(.expanded, animated: true)
        #expect(model.scrollCommand?.targetOffset == 0)
        #expect(model.scrollCommand?.animated == true)

        model.setStickyState(.partiallyCollapsed(progress: 1.5))
        #expect(model.scrollCommand?.targetOffset == 200)
        model.setStickyState(.partiallyCollapsed(progress: -0.25))
        #expect(model.scrollCommand?.targetOffset == 0)
    }

    @Test func headerlessModeResolvesCollapsedAndPreventsCollapse() {
        guard #available(iOS 17, *) else { return }
        let model = makeModel(headerHeight: 0)
        #expect(model.headerOffset == 0)
        #expect(model.stickyState == .collapsed)

        model.pageDidScroll(id: "a", y: 120)
        #expect(model.headerOffset == 0)
        #expect(model.stickyState == .collapsed)

        model.pageDidScroll(id: "a", y: -30)
        #expect(model.pullDistance == 30)

        model.setStickyState(.collapsed)
        #expect(model.scrollCommand?.targetOffset == 0)
    }

    @Test func headerHeightChangeReclampsOffsetAndReResolvesStickyState() {
        guard #available(iOS 17, *) else { return }
        let model = makeModel(headerHeight: 230)
        model.pageDidScroll(id: "a", y: 200)
        #expect(model.headerOffset == 200)
        #expect(model.stickyState == .partiallyCollapsed(progress: 200.0 / 230.0))

        model.syncConfiguration(headerHeight: 140, pageIDs: ["a", "b"])
        #expect(model.headerOffset == 140)
        #expect(model.stickyState == .collapsed)

        model.syncConfiguration(headerHeight: 230, pageIDs: ["a", "b"])
        #expect(model.headerOffset == 200)
        #expect(model.stickyState == .partiallyCollapsed(progress: 200.0 / 230.0))

        model.syncConfiguration(headerHeight: 0, pageIDs: ["a", "b"])
        #expect(model.headerOffset == 0)
        #expect(model.stickyState == .collapsed)
    }

    @Test func growingHeaderWhileDeeplyScrolledStaysCollapsed() {
        guard #available(iOS 17, *) else { return }
        let model = makeModel(headerHeight: 140)
        model.pageDidScroll(id: "a", y: 500)
        #expect(model.headerOffset == 140)
        #expect(model.stickyState == .collapsed)

        model.syncConfiguration(headerHeight: 230, pageIDs: ["a", "b"])
        #expect(model.headerOffset == 230)
        #expect(model.stickyState == .collapsed)
    }

    @Test func selectIgnoresUnknownIDWhenPagesAreConfigured() {
        guard #available(iOS 17, *) else { return }
        let model = makeModel(headerHeight: 200, pageIDs: ["a", "b"])
        model.select("a", animated: false)
        model.select("missing", animated: false)

        #expect(model.selectedID == AnyHashable("a"))
        #expect(model.activeID == AnyHashable("a"))
        model.pageDidScroll(id: "a", y: 90)
        #expect(model.headerOffset == 90)
    }

    @Test func newlyMountedActivePageAlignsToCollapsedHeaderAndIgnoresInitialZero() {
        guard #available(iOS 17, *) else { return }
        let model = makeModel(headerHeight: 200, pageIDs: ["a", "b", "c", "d"])
        model.pageDidScroll(id: "a", y: 300)
        #expect(model.headerOffset == 200)
        #expect(model.stickyState == .collapsed)

        // Jump to an unmounted page ("d"): selectedID becomes "d" before "d" appears.
        model.select("d", animated: false)
        let target = model.pageDidAppear(id: "d")
        #expect(target == 200)

        // Initial unaligned y = 0 callback must not snap the collapsed header back to expanded.
        model.pageDidScroll(id: "d", y: 0)
        #expect(model.headerOffset == 200)
        #expect(model.stickyState == .collapsed)

        // Once alignment lands at y = 200, subsequent scrolling drives the header normally.
        model.pageDidScroll(id: "d", y: 200)
        #expect(model.headerOffset == 200)
        model.pageDidScroll(id: "d", y: 50)
        #expect(model.headerOffset == 50)
        #expect(model.stickyState == .partiallyCollapsed(progress: 0.25))
    }

    @Test func remountedPageRestoresDeeperOffsetWhenCollapsed() {
        guard #available(iOS 17, *) else { return }
        let model = makeModel(headerHeight: 200, pageIDs: ["a", "b"])
        model.pageDidScroll(id: "a", y: 300)
        model.select("b", animated: false)
        model.pageDidScroll(id: "b", y: 450)

        // Simulate LazyHStack evicting "b" and later remounting it while still collapsed.
        model.pageDidDisappear(id: "b")
        #expect(model.pageDidAppear(id: "b") == 450)
    }

    @Test func performRefreshTracksRefreshingStateAndTopInset() async {
        guard #available(iOS 17, *) else { return }
        let model = makeModel(headerHeight: 200)
        model.pageDidScroll(id: "a", y: 0, topInset: 0)
        #expect(!model.isRefreshing)
        #expect(model.refreshTopInset == 0)

        await model.performRefresh {
            #expect(model.isRefreshing)
            model.pageDidScroll(id: "a", y: 0, topInset: 60)
            #expect(model.refreshTopInset == 60)
        }
        #expect(!model.isRefreshing)
        #expect(model.refreshTopInset == 0)
    }

    @Test func syncConfigurationResetsInvalidSelectedIDAndKeepsValidSelection() {
        guard #available(iOS 17, *) else { return }
        let model = makeModel(headerHeight: 200, pageIDs: ["a", "b", "c"])
        model.select("b", animated: false)
        #expect(model.selectedID == AnyHashable("b"))

        model.syncConfiguration(headerHeight: 200, pageIDs: ["b", "c"])
        #expect(model.selectedID == AnyHashable("b"))
        #expect(model.selectedIndex == 0)

        model.syncConfiguration(headerHeight: 200, pageIDs: ["a", "c"])
        #expect(model.selectedID == AnyHashable("a"))
        #expect(model.selectedIndex == 0)

        model.syncConfiguration(headerHeight: 200, pageIDs: [])
        #expect(model.selectedID == nil)
    }

    @Test func syncSelectionFromProgressResolvesNearestPageAndClamps() {
        guard #available(iOS 17, *) else { return }
        let model = makeModel(headerHeight: 200, pageIDs: ["a", "b", "c"])
        model.select("a", animated: false)

        model.updateProgress(1.8)
        model.syncSelectionFromProgress()
        #expect(model.selectedID == AnyHashable("c"))
        #expect(model.selectedIndex == 2)

        model.updateProgress(-0.4)
        model.syncSelectionFromProgress()
        #expect(model.selectedID == AnyHashable("a"))

        model.updateProgress(5.2)
        model.syncSelectionFromProgress()
        #expect(model.selectedID == AnyHashable("c"))
    }
}
