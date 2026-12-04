import UIKit
import Testing
@testable import SlidePager

@MainActor
@Suite(.tags(.uiKitHeadless))
struct CoordinatorStateTests {

    // MARK: - PageTransitionCoordinator state machine

    @Test("animated transitions serialize via explicit idle and animating states")
    func animatedTransitionStateMachine() {
        let coordinator = PageTransitionCoordinator()
        #expect(coordinator.state == .idle)
        #expect(coordinator.pendingTargetIndex == nil)

        // First transition starts immediately.
        let first = coordinator.beginAnimatedTransition(to: 1)
        guard case .start(let token1) = first else {
            Issue.record("expected .start, got \(first)")
            return
        }
        #expect(coordinator.state == .animating(token: token1, target: 1, queued: nil))
        #expect(coordinator.pendingTargetIndex == 1)

        // Overlapping transitions queue only the latest target.
        #expect(coordinator.beginAnimatedTransition(to: 2) == .queued)
        #expect(coordinator.state == .animating(token: token1, target: 1, queued: 2))
        #expect(coordinator.pendingTargetIndex == 2)

        #expect(coordinator.beginAnimatedTransition(to: 3) == .queued)
        #expect(coordinator.state == .animating(token: token1, target: 1, queued: 3))
        #expect(coordinator.pendingTargetIndex == 3)

        // Completing the first transition promotes the queued target.
        let next = coordinator.completeAnimatedTransition(
            token: token1, requestedTarget: 1, finished: true, visibleIndex: 1, selectedIndex: 0
        )
        guard case .startQueued(let nextIndex, let fromRef, let token2) = next else {
            Issue.record("expected .startQueued, got \(next)")
            return
        }
        #expect(nextIndex == 3)
        #expect(fromRef == 1)
        #expect(token2 != token1)
        #expect(coordinator.state == .animating(token: token2, target: 3, queued: nil))

        // Completing the second transition settles and returns to idle.
        let done = coordinator.completeAnimatedTransition(
            token: token2, requestedTarget: 3, finished: true, visibleIndex: 3, selectedIndex: 0
        )
        #expect(done == .settle(index: 3))
        #expect(coordinator.state == .idle)
        #expect(coordinator.pendingTargetIndex == nil)
    }

    @Test("cancelling a pending transition invalidates stale completions")
    func cancelInvalidatesStaleCompletion() {
        let coordinator = PageTransitionCoordinator()
        guard case .start(let token) = coordinator.beginAnimatedTransition(to: 2) else {
            Issue.record("expected .start")
            return
        }
        coordinator.cancelPendingTransition()
        #expect(coordinator.state == .idle)

        let stale = coordinator.completeAnimatedTransition(
            token: token, requestedTarget: 2, finished: true, visibleIndex: 2, selectedIndex: 0
        )
        #expect(stale == .ignore)
        #expect(coordinator.state == .idle)
    }

    @Test("queued target matching the landed page settles without starting another animation")
    func queuedTargetAlreadyLandedSettlesDirectly() {
        let coordinator = PageTransitionCoordinator()
        guard case .start(let token) = coordinator.beginAnimatedTransition(to: 1) else {
            Issue.record("expected .start")
            return
        }
        #expect(coordinator.beginAnimatedTransition(to: 0) == .queued)

        // First animation did not finish and landed back on 0 (matching queued 0).
        let action = coordinator.completeAnimatedTransition(
            token: token, requestedTarget: 1, finished: false, visibleIndex: 0, selectedIndex: 0
        )
        #expect(action == .settle(index: 0))
        #expect(coordinator.state == .idle)
    }

    // MARK: - HeaderHandoffCoordinator state machine

    @Test("handoff coordinator transitions cleanly between idle and coasting")
    func handoffCoastingStateTransitions() {
        let outer = StickyScrollView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let hostView = UIView(frame: outer.bounds)
        let coordinator = HeaderHandoffCoordinator()
        coordinator.attach(
            to: hostView,
            host: HeaderHandoffCoordinator.Host(
                outerScrollView: outer,
                referenceView: { hostView },
                currentPageScrollView: { nil },
                maxStickyOffset: { 200 },
                topRestingOffset: { -$0.adjustedContentInset.top },
                maxPageOffset: { _ in 0 },
                pageCanScroll: { _ in false },
                onPanBegan: {},
                onPanEnded: {}
            )
        )

        #expect(!coordinator.isDriving)
        #expect(!coordinator.isCoasting)

        // Speed below minimum does not enter coasting.
        coordinator.startCoast(fingerVelocity: 10)
        #expect(!coordinator.isCoasting)
        #expect(!coordinator.isDriving)

        // Valid flick velocity enters coasting and driving, then stops cleanly.
        coordinator.startCoast(fingerVelocity: -400)
        #expect(coordinator.isCoasting)
        #expect(coordinator.isDriving)

        coordinator.stopCoast()
        #expect(!coordinator.isCoasting)
        #expect(!coordinator.isDriving)
    }
}
