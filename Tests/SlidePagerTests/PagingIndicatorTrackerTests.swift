import CoreGraphics
import Testing
@testable import SlidePager

@Suite(.tags(.scrollMath))
struct PagingIndicatorTrackerTests {
    private let width: CGFloat = 402
    private let resting: CGFloat = 402

    private func move(
        _ tracker: inout PagingIndicatorTracker,
        offset: CGFloat,
        selected: Int,
        fingerDown: Bool = false,
        interacting: Bool = true,
        pageCount: Int = 4
    ) -> PagingIndicatorTracker.Result {
        tracker.consume(
            offsetX: offset,
            oldOffsetX: nil,
            width: width,
            interacting: interacting,
            fingerDown: fingerDown,
            selectedIndex: selected,
            pageCount: pageCount
        )
    }

    @Test("a forward swipe follows the page it started on")
    func forwardSwipeFollowsStartPage() {
        var tracker = PagingIndicatorTracker()
        _ = move(&tracker, offset: resting, selected: 0, interacting: false)

        let mid = move(&tracker, offset: resting + width * 0.5, selected: 0, fingerDown: true)
        #expect(mid == .follow(from: 0, to: 1, progress: 0.5))

        let almost = move(&tracker, offset: resting + width, selected: 0)
        #expect(almost == .follow(from: 0, to: 1, progress: 1))
    }

    @Test("selection updating before the recenter does not advance the indicator an extra tab")
    func earlySelectionUpdateDoesNotDoubleAdvance() {
        var tracker = PagingIndicatorTracker()
        _ = move(&tracker, offset: resting, selected: 0, interacting: false)
        _ = move(&tracker, offset: resting + width * 0.67, selected: 0, fingerDown: true)
        _ = move(&tracker, offset: resting + width, selected: 0)

        // The page controller commits the new page while the scroll view is
        // still one page away from center. That sample must not start a swipe
        // from the page just selected.
        let late = move(&tracker, offset: resting + width, selected: 1)
        #expect(late == .follow(from: 0, to: 1, progress: 1))

        let jump = move(&tracker, offset: resting, selected: 1)
        #expect(jump == .recentered(from: 0))

        let after = move(&tracker, offset: resting + 20, selected: 1)
        #expect(after == .unchanged)
    }

    @Test("a reverse swipe does not jump back an extra tab when selection settles early")
    func reverseSwipeDoesNotJumpBackExtraTab() {
        var tracker = PagingIndicatorTracker()
        _ = move(&tracker, offset: resting, selected: 2, interacting: false)
        _ = move(&tracker, offset: resting - width, selected: 2, fingerDown: true)

        let late = move(&tracker, offset: resting - width, selected: 1)
        #expect(late == .follow(from: 2, to: 1, progress: 1))

        let jump = move(&tracker, offset: resting, selected: 1)
        #expect(jump == .recentered(from: 2))
    }

    @Test("recenter jump while finger is still down advances cleanly to the next page")
    func recenterJumpWhileFingerDownAdvancesCleanly() {
        var tracker = PagingIndicatorTracker()
        _ = move(&tracker, offset: resting, selected: 0, interacting: false)
        _ = move(&tracker, offset: resting + width, selected: 0, fingerDown: true)

        // UIPageViewController can recenter mid-drag when dragging across a full page.
        let jump = move(&tracker, offset: resting, selected: 1, fingerDown: true)
        #expect(jump == .recentered(from: 0))

        let next = move(&tracker, offset: resting + width * 0.5, selected: 1, fingerDown: true)
        #expect(next == .follow(from: 1, to: 2, progress: 0.5))
    }

    @Test("completed swipe recentering after deceleration ends does not report cancelled")
    func completedSwipeRecenteringDoesNotReportCancelled() {
        var tracker = PagingIndicatorTracker()
        _ = move(&tracker, offset: resting, selected: 0, interacting: false)
        _ = move(&tracker, offset: resting + width, selected: 0, fingerDown: true)

        // Scroll view ends deceleration and jumps back to resting in one step.
        let settled = move(&tracker, offset: resting, selected: 0, interacting: false)
        #expect(settled == .resting)
    }

    @Test("a new finger after recenter starts from the settled page")
    func newFingerAfterRecenterStartsFromSettledPage() {
        var tracker = PagingIndicatorTracker()
        _ = move(&tracker, offset: resting, selected: 0, interacting: false)
        _ = move(&tracker, offset: resting + width, selected: 0, fingerDown: true)
        _ = move(&tracker, offset: resting, selected: 1)

        let next = move(&tracker, offset: resting + width * 0.5, selected: 1, fingerDown: true)
        #expect(next == .follow(from: 1, to: 2, progress: 0.5))
    }

    @Test("releasing back to the same page is not a recenter jump")
    func releasingBackToSamePageIsNotRecenterJump() {
        var tracker = PagingIndicatorTracker()
        _ = move(&tracker, offset: resting, selected: 0, interacting: false)
        _ = move(&tracker, offset: resting + width * 0.4, selected: 0, fingerDown: true)
        let back = move(&tracker, offset: resting + width * 0.05, selected: 0)
        guard case .follow(let from, let to, let progress) = back else {
            Issue.record("expected a follow, got \(back)")
            return
        }
        #expect(from == 0)
        #expect(to == 1)
        #expect(abs(progress - 0.05) < 0.001)
    }

    @Test("cancelled swipe returning to rest reports cancelled once")
    func cancelledSwipeReturningToRestReportsCancelledOnce() {
        var tracker = PagingIndicatorTracker()
        _ = move(&tracker, offset: resting, selected: 0, interacting: false)
        _ = move(&tracker, offset: resting + width * 0.3, selected: 0, fingerDown: true)
        _ = move(&tracker, offset: resting + width * 0.0005, selected: 0)

        let settled = move(&tracker, offset: resting, selected: 0, interacting: false)
        #expect(settled == .cancelled)

        // A later idle sample is a normal resting sample, not another cancel.
        let idle = move(&tracker, offset: resting, selected: 0, interacting: false)
        #expect(idle == .resting)
    }

    @Test("resting a full page away before recenter stays resting")
    func restingFullPageAwayBeforeRecenterStaysResting() {
        var tracker = PagingIndicatorTracker()
        _ = move(&tracker, offset: resting, selected: 0, interacting: false)
        _ = move(&tracker, offset: resting + width, selected: 0, fingerDown: true)

        let settled = move(&tracker, offset: resting + width, selected: 0, interacting: false)
        #expect(settled == .resting)
    }

    @Test("in RTL swiping toward negative offset follows forward to the next page")
    func rtlSwipeTowardNegativeOffsetFollowsForward() {
        var tracker = PagingIndicatorTracker()
        _ = tracker.consume(
            offsetX: resting, oldOffsetX: nil, width: width,
            interacting: false, fingerDown: false, selectedIndex: 0, pageCount: 4, isRightToLeft: true
        )

        let forward = tracker.consume(
            offsetX: resting - width * 0.5, oldOffsetX: resting, width: width,
            interacting: true, fingerDown: true, selectedIndex: 0, pageCount: 4, isRightToLeft: true
        )
        #expect(forward == .follow(from: 0, to: 1, progress: 0.5))

        // Reset to resting on page 1, then swipe toward positive offset (back to page 0 in RTL).
        _ = tracker.consume(
            offsetX: resting, oldOffsetX: nil, width: width,
            interacting: false, fingerDown: false, selectedIndex: 1, pageCount: 4, isRightToLeft: true
        )
        let backward = tracker.consume(
            offsetX: resting + width * 0.4, oldOffsetX: resting, width: width,
            interacting: true, fingerDown: true, selectedIndex: 1, pageCount: 4, isRightToLeft: true
        )
        guard case .follow(let from, let to, let progress) = backward else {
            Issue.record("expected follow, got \(backward)")
            return
        }
        #expect(from == 1)
        #expect(to == 0)
        #expect(abs(progress - 0.4) < 0.001)
    }

    @Test("fast finger-down reversal near center does not report recentered")
    func fastFingerDownReversalNearCenterDoesNotReportRecentered() {
        var tracker = PagingIndicatorTracker()
        _ = move(&tracker, offset: resting, selected: 0, interacting: false)
        _ = move(&tracker, offset: resting + width * 0.7, selected: 0, fingerDown: true)

        let reversed = move(&tracker, offset: resting + width * 0.02, selected: 0, fingerDown: true)
        guard case .follow(let from, let to, let progress) = reversed else {
            Issue.record("expected follow during finger-down reversal, got \(reversed)")
            return
        }
        #expect(from == 0)
        #expect(to == 1)
        #expect(abs(progress - 0.02) < 0.001)
    }

    @Test("container resize re-seeds resting offset from the new width")
    func containerResizeReseedsRestingOffset() {
        var tracker = PagingIndicatorTracker()
        _ = move(&tracker, offset: resting, selected: 0, interacting: false)

        // Container rotates to width 800; first drag sample starts from 800.
        let rotated = tracker.consume(
            offsetX: 1000,
            oldOffsetX: 800,
            width: 800,
            interacting: true,
            fingerDown: true,
            selectedIndex: 0,
            pageCount: 4
        )
        #expect(rotated == .follow(from: 0, to: 1, progress: 0.25))
    }
}
