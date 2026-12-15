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
        #expect(model.headerOffset == 140)
        #expect(model.stickyState == .partiallyCollapsed(progress: 140.0 / 230.0))

        model.syncConfiguration(headerHeight: 0, pageIDs: ["a", "b"])
        #expect(model.headerOffset == 0)
        #expect(model.stickyState == .collapsed)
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
