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

    struct PagingHost {
        let isPagingEnabled: () -> Bool
        let coordinatesNestedHorizontalScrollViews: () -> Bool
        let selectedIndex: () -> Int
        let pageCount: () -> Int
    }

    private(set) var state: State = .idle
    private var nextToken: Int = 0
    var indicator = PagingIndicatorTracker()

    private var pagingOffsetObservation: NSKeyValueObservation?
    nonisolated(unsafe) private weak var configuredPagingScrollView: UIScrollView?
    private var pagingHost: PagingHost?
    private var onPagingScroll: ((UIScrollView, CGFloat?) -> Void)?
    private var isClampingPagingOffset = false

    deinit {
        guard let paging = configuredPagingScrollView else { return }
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                StickyPanBypass.clearPolicy(on: paging)
                StickyPanBypass.clearNestedHorizontalPolicy(on: paging)
            }
        } else {
            DispatchQueue.main.async {
                StickyPanBypass.clearPolicy(on: paging)
                StickyPanBypass.clearNestedHorizontalPolicy(on: paging)
            }
        }
    }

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

    func installPagingPanRelay(on paging: UIScrollView, host: PagingHost) {
        pagingHost = host
        guard configuredPagingScrollView !== paging else { return }
        configuredPagingScrollView = paging
        let pan = paging.panGestureRecognizer
        // The scroll view must remain its pan's delegate. A policy consulted
        // from gestureRecognizerShouldBegin yields vertical drags and lets
        // nested horizontal scroll views (e.g. carousels) scroll before paging.
        StickyPanBypass.setPolicy(on: paging) { [weak self, weak paging] pan in
            let velocity = pan.velocity(in: pan.view)
            let clearlyVertical = abs(velocity.y) > abs(velocity.x) && abs(velocity.y) > ScrollRules.epsilon
            if clearlyVertical { return false }
            guard let self,
                  let paging,
                  let host = self.pagingHost,
                  host.coordinatesNestedHorizontalScrollViews()
            else { return true }
            let location = pan.location(in: paging)
            guard let nested = Self.nestedHorizontalScrollView(at: location, in: paging) else {
                return true
            }
            StickyPanBypass.ensureShouldBeginHooked(for: nested)
            let translation = pan.translation(in: paging)
            let dx = abs(velocity.x) > ScrollRules.epsilon ? velocity.x : translation.x
            let directions = self.pagingDirections(in: paging, host: host)
            let nestedConsumes = ScrollRules.nestedHorizontalShouldConsume(
                dx: dx,
                nested: ScrollViewMetrics.horizontalContext(of: nested),
                canPageDraggingLeft: directions.canPageDraggingLeft,
                canPageDraggingRight: directions.canPageDraggingRight
            )
            return !nestedConsumes
        }
        StickyPanBypass.setNestedHorizontalPolicy(on: paging) { [weak self, weak paging] scrollView, pan in
            guard let self,
                  let paging,
                  let host = self.pagingHost,
                  host.coordinatesNestedHorizontalScrollViews(),
                  ScrollViewMetrics.canScrollHorizontally(scrollView)
            else { return true }
            let velocity = pan.velocity(in: scrollView)
            let translation = pan.translation(in: scrollView)
            let dx = abs(velocity.x) > ScrollRules.epsilon ? velocity.x : translation.x
            let dy = abs(velocity.y) > ScrollRules.epsilon ? velocity.y : translation.y
            guard abs(dx) > abs(dy), abs(dx) > ScrollRules.epsilon else { return true }
            let directions = self.pagingDirections(in: paging, host: host)
            return ScrollRules.nestedHorizontalShouldConsume(
                dx: dx,
                nested: ScrollViewMetrics.horizontalContext(of: scrollView),
                canPageDraggingLeft: directions.canPageDraggingLeft,
                canPageDraggingRight: directions.canPageDraggingRight
            )
        }
        StickyPanBypass.install(for: pan)
        paging.isDirectionalLockEnabled = true
        paging.delaysContentTouches = false
        paging.scrollsToTop = false
        if #available(iOS 17.4, *) {
            paging.bouncesVertically = false
        }
    }

    static func nestedHorizontalScrollView(at point: CGPoint, in paging: UIScrollView) -> UIScrollView? {
        var current = paging.hitTest(point, with: nil)
        while let candidate = current, candidate !== paging {
            if let scrollView = candidate as? UIScrollView,
               ScrollViewMetrics.canScrollHorizontally(scrollView) {
                return scrollView
            }
            current = candidate.superview
        }
        return nil
    }

    private func pagingDirections(
        in paging: UIScrollView,
        host: PagingHost
    ) -> (canPageDraggingLeft: Bool, canPageDraggingRight: Bool) {
        let count = host.pageCount()
        guard host.isPagingEnabled(), count > 1 else {
            return (false, false)
        }
        let index = host.selectedIndex()
        let hasPrevious = index > 0
        let hasNext = index < count - 1
        let isRTL = paging.effectiveUserInterfaceLayoutDirection == .rightToLeft
        if isRTL {
            return (canPageDraggingLeft: hasPrevious, canPageDraggingRight: hasNext)
        }
        return (canPageDraggingLeft: hasNext, canPageDraggingRight: hasPrevious)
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
