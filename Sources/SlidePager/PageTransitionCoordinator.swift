import UIKit

/// Coordinates programmatic page transitions (serializing overlapping animated
/// `UIPageViewController.setViewControllers` calls) and tracks horizontal swipe
/// progress for the tab indicator.
@MainActor
final class PageTransitionCoordinator {
    /// Explicit state machine for programmatic page transitions.
    enum State: Equatable {
        case idle
        case animating(token: Int, target: Int, queued: Int?)

        /// The target page currently being transitioned to (or queued next).
        var activeTarget: Int? {
            switch self {
            case .idle: return nil
            case .animating(_, let target, let queued): return queued ?? target
            }
        }

        var isAnimating: Bool {
            if case .animating = self { return true }
            return false
        }
    }

    enum StartAction: Equatable {
        /// A previous animated transition is in flight; this target has been queued.
        case queued
        /// Start `setViewControllers` now with the given cancellation token.
        case start(token: Int)
    }

    enum CompletionAction: Equatable {
        /// Stale or cancelled completion; do nothing.
        case ignore
        /// A queued target is waiting; start the next animated transition.
        case startQueued(index: Int, fromReference: Int, token: Int)
        /// No queued target remains; settle on `index`.
        case settle(index: Int)
    }

    private(set) var state: State = .idle
    private var nextToken: Int = 0
    var indicator = PagingIndicatorTracker()

    private var pagingOffsetObservation: NSKeyValueObservation?
    private weak var configuredPagingScrollView: UIScrollView?
    private var onPagingScroll: ((UIScrollView, CGFloat?) -> Void)?
    private var isClampingPagingOffset = false

    var pendingTargetIndex: Int? { state.activeTarget }

    /// Cancels any in-flight programmatic transition and invalidates its token.
    func cancelPendingTransition() {
        nextToken += 1
        state = .idle
    }

    /// Resets both transition state and indicator tracking (e.g. when `pages` changes).
    func reset(pagingScrollView: UIScrollView?) {
        cancelPendingTransition()
        let validPaging = pagingScrollView.flatMap { $0.bounds.width > 1 ? $0 : nil }
        indicator = PagingIndicatorTracker(
            restingOffsetX: validPaging?.contentOffset.x,
            restingWidth: validPaging?.bounds.width
        )
    }

    /// Decides whether an animated programmatic transition should begin immediately
    /// or be queued behind the active `UIPageViewController` animation.
    func beginAnimatedTransition(to index: Int) -> StartAction {
        switch state {
        case .animating(let token, let target, _):
            state = .animating(token: token, target: target, queued: index)
            return .queued
        case .idle:
            nextToken += 1
            let token = nextToken
            state = .animating(token: token, target: index, queued: nil)
            return .start(token: token)
        }
    }

    /// Processes completion of an animated `setViewControllers` call.
    func completeAnimatedTransition(
        token: Int,
        requestedTarget: Int,
        finished: Bool,
        visibleIndex: Int?,
        selectedIndex: Int
    ) -> CompletionAction {
        guard case .animating(let activeToken, _, let queued) = state, activeToken == token else {
            return .ignore
        }
        if let queuedIndex = queued {
            let landed = finished ? requestedTarget : (visibleIndex ?? selectedIndex)
            if queuedIndex != landed {
                nextToken += 1
                let next = nextToken
                state = .animating(token: next, target: queuedIndex, queued: nil)
                return .startQueued(index: queuedIndex, fromReference: landed, token: next)
            }
            state = .idle
            return .settle(index: landed)
        }
        state = .idle
        if finished {
            return .settle(index: requestedTarget)
        }
        guard let currentIndex = visibleIndex else { return .ignore }
        return .settle(index: currentIndex)
    }

    // MARK: - Paging scroll view observation & pan relay

    func installPagingPanRelay(on paging: UIScrollView) {
        guard configuredPagingScrollView !== paging else { return }
        configuredPagingScrollView = paging
        let pan = paging.panGestureRecognizer
        // The scroll view must remain its pan's delegate. A policy consulted
        // from gestureRecognizerShouldBegin yields vertical drags instead.
        StickyPanBypass.setPolicy(on: paging) { pan in
            let velocity = pan.velocity(in: pan.view)
            let clearlyVertical = abs(velocity.y) > abs(velocity.x) && abs(velocity.y) > ScrollRules.epsilon
            return !clearlyVertical
        }
        StickyPanBypass.install(for: pan)
        paging.isDirectionalLockEnabled = true
        paging.delaysContentTouches = false
        paging.scrollsToTop = false
        if #available(iOS 17.4, *) {
            paging.bouncesVertically = false
        }
    }

    func observePagingScroll(
        on paging: UIScrollView,
        onChange: @escaping (UIScrollView, CGFloat?) -> Void
    ) {
        onPagingScroll = onChange
        guard pagingOffsetObservation == nil else { return }
        pagingOffsetObservation = paging.observe(\.contentOffset, options: [.old, .new]) { [weak self] scrollView, change in
            MainActor.assumeIsolated {
                self?.onPagingScroll?(scrollView, change.oldValue?.x)
            }
        }
    }

    /// Clamps stray vertical offsets on the paging scroll view and advances
    /// `PagingIndicatorTracker`. Returns `nil` when the sample should be ignored.
    func consumePagingScroll(
        _ scrollView: UIScrollView,
        oldOffsetX: CGFloat?,
        selectedIndex: Int,
        pageCount: Int
    ) -> PagingIndicatorTracker.Result? {
        if isClampingPagingOffset { return nil }
        // The page controller's scroll view is horizontal. A vertical component
        // moves the whole page — the grid jumps up — before the page scroll view
        // continues the drag. Keep that axis pinned.
        if abs(scrollView.contentOffset.y) > ScrollRules.epsilon {
            isClampingPagingOffset = true
            var offset = scrollView.contentOffset
            offset.y = 0
            scrollView.contentOffset = offset
            isClampingPagingOffset = false
        }
        // Ignore offset samples produced by an in-flight programmatic
        // `setViewControllers(..., animated: true)` so they never overwrite
        // `indicator.restingOffsetX` with a mid-animation X offset.
        guard pendingTargetIndex == nil else { return nil }
        let width = scrollView.bounds.width
        guard width > 1 else { return nil }
        let interacting = scrollView.isTracking || scrollView.isDragging || scrollView.isDecelerating
        return indicator.consume(
            offsetX: scrollView.contentOffset.x,
            oldOffsetX: oldOffsetX,
            width: width,
            interacting: interacting,
            fingerDown: scrollView.isTracking || scrollView.isDragging,
            selectedIndex: selectedIndex,
            pageCount: pageCount,
            isRightToLeft: scrollView.effectiveUserInterfaceLayoutDirection == .rightToLeft
        )
    }
}
