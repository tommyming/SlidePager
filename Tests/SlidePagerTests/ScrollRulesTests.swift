import CoreGraphics
import Foundation
import Testing
@testable import SlidePager

/// The decision table for the nested-scroll coordinator — happy paths.
/// Edge cases live in `ScrollRulesAdditionalTests`.
@Suite(.tags(.scrollMath))
struct ScrollRulesTests {

    // MARK: - pageMustHoldTop

    @Test("pageMustHoldTop pins the page until the sticky point", arguments: [
        (CGFloat(0), CGFloat(200), true),    // header fully visible
        (199, 200, true),                    // one point of header left
        (-20, 200, true),                    // top rubber-band still means header visible
        (200, 200, false),                   // at the sticky point the page is free
        (250, 200, false),                   // past it too
        (0, 0, false),                       // no header (or none past the inset): pinned immediately
    ])
    func pageMustHoldTop(outerY: CGFloat, maxSticky: CGFloat, holds: Bool) {
        #expect(
            ScrollRules.pageMustHoldTop(outerOffsetY: outerY, maxStickyOffset: maxSticky) == holds
        )
    }

    // MARK: - outerMustHoldSticky

    @Test("Outer must hold sticky while page is below top")
    func outerMustHoldStickyWhilePageBelowTop() {
        #expect(ScrollRules.outerMustHoldSticky(
            pageOffsetY: 120, pageTopOffsetY: 0, outerOffsetY: 199, maxStickyOffset: 200
        ))
    }

    @Test("Outer is free when the page is at top")
    func outerIsFreeWhenPageAtTop() {
        #expect(!ScrollRules.outerMustHoldSticky(
            pageOffsetY: 0, pageTopOffsetY: 0, outerOffsetY: 199, maxStickyOffset: 200
        ))
        // Page in its own top bounce region also counts as "at top".
        #expect(!ScrollRules.outerMustHoldSticky(
            pageOffsetY: -10, pageTopOffsetY: 0, outerOffsetY: 200, maxStickyOffset: 200
        ))
    }

    @Test("Outer is free when already at the sticky offset")
    func outerIsFreeWhenAlreadyAtStickyOffset() {
        #expect(!ScrollRules.outerMustHoldSticky(
            pageOffsetY: 120, pageTopOffsetY: 0, outerOffsetY: 200, maxStickyOffset: 200
        ))
    }

    @Test("Outer must hold sticky respects page insets")
    func outerMustHoldStickyRespectsPageInsets() {
        // A page with a top content inset of 88 rests at -88, not 0.
        #expect(ScrollRules.outerMustHoldSticky(
            pageOffsetY: 0, pageTopOffsetY: -88, outerOffsetY: 150, maxStickyOffset: 200
        ))
        #expect(!ScrollRules.outerMustHoldSticky(
            pageOffsetY: -88, pageTopOffsetY: -88, outerOffsetY: 150, maxStickyOffset: 200
        ))
    }

    // MARK: - pagePanShouldBegin

    @Test("Page pan yields while the header is visible")
    func pagePanYieldsWhileHeaderVisible() {
        #expect(!ScrollRules.pagePanShouldBegin(
            headerVisible: true, velocity: .zero, pageOffsetY: 0, pageTopY: 0
        ))
        #expect(!ScrollRules.pagePanShouldBegin(
            headerVisible: true, velocity: CGPoint(x: 2, y: -40), pageOffsetY: 0, pageTopY: 0
        ))
        // A clearly horizontal pan can stay with the page.
        #expect(ScrollRules.pagePanShouldBegin(
            headerVisible: true, velocity: CGPoint(x: 40, y: 2), pageOffsetY: 0, pageTopY: 0
        ))
    }

    @Test("Page pan yields a pull-down at top")
    func pagePanYieldsPullDownAtTop() {
        #expect(!ScrollRules.pagePanShouldBegin(
            headerVisible: false, velocity: CGPoint(x: 0, y: 30), pageOffsetY: 0, pageTopY: 0
        ))
        #expect(ScrollRules.pagePanShouldBegin(
            headerVisible: false, velocity: CGPoint(x: 0, y: -30), pageOffsetY: 0, pageTopY: 0
        ))
        // Scrolled page keeps a pull-down; the header waits until the page is at top.
        #expect(ScrollRules.pagePanShouldBegin(
            headerVisible: false, velocity: CGPoint(x: 0, y: 30), pageOffsetY: 80, pageTopY: 0
        ))
    }

    // MARK: - transferDrag

    @Test("Transfer drag collapses the header before the page")
    func transferDragCollapsesHeaderBeforePage() {
        let moved = ScrollRules.transferDrag(
            pageOffsetY: 40, pageStartY: 0, pageTopY: 0, outerStartY: 0, maxStickyOffset: 200
        )
        #expect(abs(moved.outerY - 40) < 0.01)
        #expect(abs(moved.pageY - 0) < 0.01)

        let handedOff = ScrollRules.transferDrag(
            pageOffsetY: 250, pageStartY: 0, pageTopY: 0, outerStartY: 0, maxStickyOffset: 200
        )
        #expect(abs(handedOff.outerY - 200) < 0.01)
        #expect(abs(handedOff.pageY - 50) < 0.01)
    }

    @Test("Transfer drag expands the header on pull-down")
    func transferDragExpandsHeaderOnPullDown() {
        let expanded = ScrollRules.transferDrag(
            pageOffsetY: -30, pageStartY: 0, pageTopY: 0, outerStartY: 80, maxStickyOffset: 200
        )
        #expect(abs(expanded.outerY - 50) < 0.01)
        #expect(abs(expanded.pageY - 0) < 0.01)
    }

    // MARK: - coasting

    @Test("Coast distance decays in the finger direction")
    func coastDistanceDecaysInFingerDirection() {
        #expect(ScrollRules.coastDistance(velocity: 1000, decelerationRate: 0.998, time: 0) == 0)

        let opening = ScrollRules.coastDistance(velocity: 800, decelerationRate: 0.998, time: 0.25)
        #expect(opening > 0)
        #expect(opening < 800 * 0.25)

        let collapsing = ScrollRules.coastDistance(velocity: -800, decelerationRate: 0.998, time: 0.25)
        #expect(collapsing < 0)

        #expect(abs(ScrollRules.coastSpeed(velocity: 800, decelerationRate: 0.998, time: 0.5)) < 800)
    }

    // MARK: - linkedOffsets

    @Test("Linked offsets are continuous across the boundary")
    func linkedOffsetsAreContinuousAcrossBoundary() {
        // Header collapsing, then the page continues at the same rate.
        let inHeader = ScrollRules.linkedOffsets(
            fingerDown: -40, outerStartY: 0, pageStartY: 0, pageTopY: 0, maxStickyOffset: 200
        )
        #expect(abs(inHeader.outerY - 40) < 0.01)
        #expect(abs(inHeader.pageY - 0) < 0.01)

        let intoPage = ScrollRules.linkedOffsets(
            fingerDown: -250, outerStartY: 0, pageStartY: 0, pageTopY: 0, maxStickyOffset: 200
        )
        #expect(abs(intoPage.outerY - 200) < 0.01)
        #expect(abs(intoPage.pageY - 50) < 0.01)

        // Page scrolling back to its top, then the header opens with no jump.
        let inPage = ScrollRules.linkedOffsets(
            fingerDown: 40, outerStartY: 200, pageStartY: 100, pageTopY: 0, maxStickyOffset: 200
        )
        #expect(abs(inPage.outerY - 200) < 0.01)
        #expect(abs(inPage.pageY - 60) < 0.01)

        let atTop = ScrollRules.linkedOffsets(
            fingerDown: 100, outerStartY: 200, pageStartY: 100, pageTopY: 0, maxStickyOffset: 200
        )
        #expect(abs(atTop.outerY - 200) < 0.01)
        #expect(abs(atTop.pageY - 0) < 0.01)

        let intoHeader = ScrollRules.linkedOffsets(
            fingerDown: 130, outerStartY: 200, pageStartY: 100, pageTopY: 0, maxStickyOffset: 200
        )
        #expect(abs(intoHeader.outerY - 170) < 0.01)
        #expect(abs(intoHeader.pageY - 0) < 0.01)
    }

    // MARK: - negative minOuterOffset (UIRefreshControl)

    @Test("linkedOffsets, transferDrag, and takeover respect negative minOuterOffset")
    func negativeMinOuterOffsetPreservesRefreshInset() {
        let linked = ScrollRules.linkedOffsets(
            fingerDown: 300,
            outerStartY: 100,
            pageStartY: 0,
            pageTopY: 0,
            maxStickyOffset: 200,
            minOuterOffset: -60
        )
        #expect(abs(linked.outerY - (-60)) < 0.01)
        #expect(abs(linked.pageY - 0) < 0.01)

        let transferred = ScrollRules.transferDrag(
            pageOffsetY: -100,
            pageStartY: 0,
            pageTopY: 0,
            outerStartY: 20,
            maxStickyOffset: 200,
            minOuterOffset: -60
        )
        #expect(abs(transferred.outerY - (-60)) < 0.01)
        #expect(abs(transferred.pageY - (-20)) < 0.01)

        let takeover = ScrollRules.outerOffsetAtPageTopTakeover(
            fingerDown: 350,
            pageStartY: 50,
            pageTopY: 0,
            maxStickyOffset: 200,
            minOuterOffset: -60
        )
        #expect(abs(takeover - (-60)) < 0.01)
    }

    @Test("page-top takeover keeps the leftover pull on the header")
    func pageTopTakeoverKeepsLeftoverPullOnHeader() {
        let outer = ScrollRules.outerOffsetAtPageTopTakeover(
            fingerDown: 58.3, pageStartY: 51.3, pageTopY: 0, maxStickyOffset: 230
        )
        #expect(abs(outer - 223.0) < 0.1)
        let stillInPage = ScrollRules.outerOffsetAtPageTopTakeover(
            fingerDown: 20, pageStartY: 51.3, pageTopY: 0, maxStickyOffset: 230
        )
        #expect(abs(stillInPage - 230) < 0.01)
    }

    // MARK: - snapTarget

    @Test("snapTarget resolves expanded or collapsed around threshold and ignores resting extremes")
    func snapTargetResolvesAroundThreshold() {
        #expect(ScrollRules.snapTarget(outerOffsetY: 0, maxStickyOffset: 200, threshold: 0.5) == nil)
        #expect(ScrollRules.snapTarget(outerOffsetY: 200, maxStickyOffset: 200, threshold: 0.5) == nil)
        #expect(ScrollRules.snapTarget(outerOffsetY: 50, maxStickyOffset: 0, threshold: 0.5) == nil)

        #expect(ScrollRules.snapTarget(outerOffsetY: 90, maxStickyOffset: 200, threshold: 0.5) == .expanded)
        #expect(ScrollRules.snapTarget(outerOffsetY: 100, maxStickyOffset: 200, threshold: 0.5) == .collapsed)
        #expect(ScrollRules.snapTarget(outerOffsetY: 70, maxStickyOffset: 200, threshold: 0.3) == .collapsed)

        // Respects negative minOuterOffset when refreshing.
        #expect(ScrollRules.snapTarget(outerOffsetY: -60, maxStickyOffset: 200, minOuterOffset: -60, threshold: 0.5) == nil)
        #expect(ScrollRules.snapTarget(outerOffsetY: -20, maxStickyOffset: 200, minOuterOffset: -60, threshold: 0.5) == .expanded)
    }

    // MARK: - nestedHorizontalShouldConsume

    @Test("nested horizontal scroll views consume drags inside bounds and yield to paging at edges")
    func nestedHorizontalScrollCoordinationRules() {
        let mid = ScrollRules.NestedHorizontalContext(offsetX: 120, minOffsetX: 0, maxOffsetX: 400)
        // Mid-carousel consumes both left and right drags even when adjacent pages exist.
        #expect(ScrollRules.nestedHorizontalShouldConsume(
            dx: -100, nested: mid, canPageDraggingLeft: true, canPageDraggingRight: true
        ))
        #expect(ScrollRules.nestedHorizontalShouldConsume(
            dx: 100, nested: mid, canPageDraggingLeft: true, canPageDraggingRight: true
        ))

        // At left edge (offsetX == 0): dragging right yields if pager can go right, else bounces.
        let atLeft = ScrollRules.NestedHorizontalContext(offsetX: 0, minOffsetX: 0, maxOffsetX: 400)
        #expect(!ScrollRules.nestedHorizontalShouldConsume(
            dx: 100, nested: atLeft, canPageDraggingLeft: true, canPageDraggingRight: true
        ))
        #expect(ScrollRules.nestedHorizontalShouldConsume(
            dx: 100, nested: atLeft, canPageDraggingLeft: true, canPageDraggingRight: false
        ))
        // Dragging left from left edge still scrolls carousel.
        #expect(ScrollRules.nestedHorizontalShouldConsume(
            dx: -100, nested: atLeft, canPageDraggingLeft: true, canPageDraggingRight: true
        ))

        // At right edge (offsetX == 400): dragging left yields if pager can go left, else bounces.
        let atRight = ScrollRules.NestedHorizontalContext(offsetX: 400, minOffsetX: 0, maxOffsetX: 400)
        #expect(!ScrollRules.nestedHorizontalShouldConsume(
            dx: -100, nested: atRight, canPageDraggingLeft: true, canPageDraggingRight: true
        ))
        #expect(ScrollRules.nestedHorizontalShouldConsume(
            dx: -100, nested: atRight, canPageDraggingLeft: false, canPageDraggingRight: true
        ))

        // Non-scrollable horizontal view never consumes.
        let nonScrollable = ScrollRules.NestedHorizontalContext(offsetX: 0, minOffsetX: 0, maxOffsetX: 0)
        #expect(!ScrollRules.nestedHorizontalShouldConsume(
            dx: -100, nested: nonScrollable, canPageDraggingLeft: true, canPageDraggingRight: true
        ))
    }

    @Test("nested child UIPageViewController capability prioritizes child and hands off at edges in LTR and RTL")
    func nestedPageCapabilityAndMultiLevelChain() {
        // LTR first sub-page (hasNext only): consumes left drag, yields right drag to parent.
        let firstLTR = ScrollRules.nestedPageCapability(hasPrevious: false, hasNext: true, isRightToLeft: false)
        #expect(ScrollRules.nestedHorizontalShouldConsume(
            dx: -100, capability: firstLTR, canPageDraggingLeft: true, canPageDraggingRight: true
        ))
        #expect(!ScrollRules.nestedHorizontalShouldConsume(
            dx: 100, capability: firstLTR, canPageDraggingLeft: true, canPageDraggingRight: true
        ))
        // Ambiguous zero-velocity drag gives child first priority.
        #expect(ScrollRules.nestedHorizontalShouldConsume(
            dx: 0, capability: firstLTR, canPageDraggingLeft: true, canPageDraggingRight: true
        ))

        // LTR last sub-page (hasPrevious only): yields left drag to parent, consumes right drag.
        let lastLTR = ScrollRules.nestedPageCapability(hasPrevious: true, hasNext: false, isRightToLeft: false)
        #expect(!ScrollRules.nestedHorizontalShouldConsume(
            dx: -100, capability: lastLTR, canPageDraggingLeft: true, canPageDraggingRight: true
        ))
        #expect(ScrollRules.nestedHorizontalShouldConsume(
            dx: 100, capability: lastLTR, canPageDraggingLeft: true, canPageDraggingRight: true
        ))

        // Single-page child deck never consumes swipes.
        let single = ScrollRules.nestedPageCapability(hasPrevious: false, hasNext: false, isRightToLeft: false)
        #expect(!ScrollRules.nestedHorizontalShouldConsume(
            dx: -100, capability: single, canPageDraggingLeft: true, canPageDraggingRight: true
        ))

        // RTL first sub-page (hasNext only): advancing drags right (dx > 0).
        let firstRTL = ScrollRules.nestedPageCapability(hasPrevious: false, hasNext: true, isRightToLeft: true)
        #expect(ScrollRules.nestedHorizontalShouldConsume(
            dx: 100, capability: firstRTL, canPageDraggingLeft: true, canPageDraggingRight: true
        ))
        #expect(!ScrollRules.nestedHorizontalShouldConsume(
            dx: -100, capability: firstRTL, canPageDraggingLeft: true, canPageDraggingRight: true
        ))

        // 3-level nesting: carousel at right edge inside child pager (first sub-page) inside middle parent tab.
        let carouselAtRight = ScrollRules.NestedHorizontalContext(
            offsetX: 400, minOffsetX: 0, maxOffsetX: 400
        ).capability
        let chain = [carouselAtRight, firstLTR]
        // Dragging left: carousel yields at right edge -> child pager (index 1) owns it.
        #expect(ScrollRules.innermostHorizontalOwner(
            dx: -100, chain: chain, outerCanPageDraggingLeft: true, outerCanPageDraggingRight: true
        ) == 1)
        // Dragging right: carousel still has room -> carousel (index 0) owns it.
        #expect(ScrollRules.innermostHorizontalOwner(
            dx: 100, chain: chain, outerCanPageDraggingLeft: true, outerCanPageDraggingRight: true
        ) == 0)

        // Carousel at left edge + child pager at first sub-page + dragging right -> parent (nil) owns it.
        let carouselAtLeft = ScrollRules.NestedHorizontalContext(
            offsetX: 0, minOffsetX: 0, maxOffsetX: 400
        ).capability
        #expect(ScrollRules.innermostHorizontalOwner(
            dx: 100, chain: [carouselAtLeft, firstLTR], outerCanPageDraggingLeft: true, outerCanPageDraggingRight: true
        ) == nil)
        // Empty chain (normal single-page tab) -> parent (nil) owns it.
        #expect(ScrollRules.innermostHorizontalOwner(
            dx: -100, chain: [], outerCanPageDraggingLeft: true, outerCanPageDraggingRight: true
        ) == nil)
    }
}
