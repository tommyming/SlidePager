import CoreGraphics

/// Decides how the tab indicator should move while `UIPageViewController` scrolls.
///
/// The page controller reports the new page — and the container updates
/// `selectedIndex` — while its scroll view is still sitting a full page away
/// from the resting offset. A later sample of that same offset must not be
/// read as a new swipe that starts at the page just selected. After the
/// controller jumps the scroll view back to center, further samples are
/// ignored until the gesture ends.
struct PagingIndicatorTracker: Equatable {
    private(set) var restingOffsetX: CGFloat?
    private var restingWidth: CGFloat?
    private var lastProgress: CGFloat = 0
    private var originIndex: Int?
    private var suppressFollow = false
    private var didFollowInGesture = false

    init(restingOffsetX: CGFloat? = nil, restingWidth: CGFloat? = nil) {
        self.restingOffsetX = restingOffsetX
        self.restingWidth = restingWidth
    }

    enum Result: Equatable {
        /// The scroll view is at rest. Sync the selection from the visible page.
        case resting
        /// The page controller recentered after a swipe starting at `from`.
        /// Pin the indicator to the landed page without snapping back to `from`.
        case recentered(from: Int?)
        /// An interactive swipe returned to its starting page without switching.
        /// Re-pin the indicator so tracking state is cleared cleanly.
        case cancelled
        /// Slide the indicator from `from` toward `to`. `progress` is 0...1.
        case follow(from: Int, to: Int, progress: CGFloat)
        /// Interacting, but the indicator should stay where it is.
        case unchanged
    }

    mutating func consume(
        offsetX: CGFloat,
        oldOffsetX: CGFloat?,
        width: CGFloat,
        interacting: Bool,
        fingerDown: Bool,
        selectedIndex: Int,
        pageCount: Int,
        isRightToLeft: Bool = false
    ) -> Result {
        guard width > 1, pageCount > 0 else { return .unchanged }
        if !interacting {
            let previousResting = restingOffsetX
            let previousLastProgress = lastProgress
            let wasFollowing = didFollowInGesture
            restingOffsetX = offsetX
            restingWidth = width
            lastProgress = 0
            originIndex = nil
            suppressFollow = false
            didFollowInGesture = false
            // Only treat returning to the resting offset as a cancellation when
            // the gesture never crossed the halfway point. A jump back to center
            // from >= 0.5 is a completed-swipe recenter, not a cancel.
            if wasFollowing,
               abs(previousLastProgress) < 0.5,
               let previousResting,
               abs(offsetX - previousResting) < width * 0.05 {
                return .cancelled
            }
            return .resting
        }
        // A new finger starts a new gesture, even if the previous recenter
        // has not yet been followed by a resting sample.
        if fingerDown {
            suppressFollow = false
        }
        // Capture the page this gesture started on only while following it.
        // A sample after the recenter must not adopt the page just selected.
        if !suppressFollow, originIndex == nil {
            originIndex = selectedIndex
        }
        if restingOffsetX == nil || (restingWidth != nil && abs(restingWidth! - width) > 1) {
            restingOffsetX = oldOffsetX ?? offsetX
            restingWidth = width
        }
        let resting = restingOffsetX ?? width
        let progress = (offsetX - resting) / width
        // The page controller jumps the scroll view back to exact center when a
        // swipe completes — even if the finger is still down during a full-page
        // drag or rapid consecutive swipe. That is not the user dragging back.
        if abs(progress) < 0.01, abs(progress - lastProgress) > 0.5 {
            let origin = originIndex
            lastProgress = 0
            originIndex = nil
            suppressFollow = true
            didFollowInGesture = false
            return .recentered(from: origin)
        }
        guard !suppressFollow else { return .unchanged }
        lastProgress = progress
        guard abs(progress) > 0.001 else { return .unchanged }
        let from = originIndex ?? selectedIndex
        let forward = isRightToLeft ? (progress < 0) : (progress > 0)
        let to = forward ? min(pageCount - 1, from + 1) : max(0, from - 1)
        guard to != from, pagesContain(from, to, pageCount: pageCount) else { return .unchanged }
        didFollowInGesture = true
        return .follow(from: from, to: to, progress: min(1, abs(progress)))
    }

    private func pagesContain(_ from: Int, _ to: Int, pageCount: Int) -> Bool {
        (0..<pageCount).contains(from) && (0..<pageCount).contains(to)
    }
}
