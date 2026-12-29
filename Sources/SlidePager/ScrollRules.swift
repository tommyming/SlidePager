import CoreGraphics

/// The pure decision table for the nested-scroll coordinator.
///
/// Two invariants define the entire system:
///
/// 1. While the header is (even partly) visible, the current page's scroll
///    view sits at its top resting offset — the outer scroll view owns the
///    vertical pan.
/// 2. While the current page is scrolled beyond its top, the outer scroll view
///    sits exactly at the sticky offset (tabs pinned) — the page owns the
///    vertical pan.
///
/// Both pans are recognized together when UIKit allows it (see
/// `StickyScrollView`). When a drag starts inside `UIPageViewController`, the
/// page pan often tracks alone — `transferDrag` then moves the header by the
/// same distance the page tried to scroll.
enum ScrollRules {
    /// Tolerance for floating-point scroll offsets.
    static let epsilon: CGFloat = 0.5

    /// Flicks slower than this (points per second) do not coast.
    static let minimumCoastSpeed: CGFloat = 50

    /// Maximum gap (seconds) between consecutive deceleration KVO samples.
    /// Anything older belongs to a previous gesture and must not seed a coast.
    static let maximumDecelSampleGap: CGFloat = 0.1

    /// Upper bound (points per second) on velocity derived from KVO deceleration
    /// samples so tiny frame deltas cannot launch an extreme coast.
    static let maximumDerivedCoastSpeed: CGFloat = 6000

    /// Finger-down velocity (points per second) derived from two consecutive
    /// page-deceleration samples, or `nil` if the gap is stale/too small or
    /// slower than `minimumCoastSpeed`.
    static func derivedCoastVelocity(
        previousOffsetY: CGFloat,
        currentOffsetY: CGFloat,
        deltaTime: CGFloat
    ) -> CGFloat? {
        guard deltaTime > 0.001, deltaTime <= maximumDecelSampleGap else { return nil }
        // Offset falling means the finger was moving down.
        let fingerVelocity = -(currentOffsetY - previousOffsetY) / deltaTime
        guard fingerVelocity >= minimumCoastSpeed else { return nil }
        return min(fingerVelocity, maximumDerivedCoastSpeed)
    }

    /// Distance a finger-direction velocity coasts in `time` seconds.
    ///
    /// Matches `UIScrollView`: speed is multiplied by `decelerationRate` every
    /// millisecond. Positive velocity moves the finger down (header expands).
    static func coastDistance(velocity: CGFloat, decelerationRate: CGFloat, time: CGFloat) -> CGFloat {
        guard abs(velocity) > 0, decelerationRate > 0, decelerationRate < 1, time > 0 else { return 0 }
        let lnRate = log(decelerationRate)
        guard lnRate < -0.000_001 else { return velocity * time }
        return velocity * (pow(decelerationRate, 1000 * time) - 1) / (1000 * lnRate)
    }

    /// Remaining finger-direction speed after coasting for `time` seconds.
    static func coastSpeed(velocity: CGFloat, decelerationRate: CGFloat, time: CGFloat) -> CGFloat {
        guard decelerationRate > 0, decelerationRate < 1, time >= 0 else { return 0 }
        return velocity * pow(decelerationRate, 1000 * time)
    }

    /// `true` when a pan is clearly horizontal, so it belongs to paging rather
    /// than the sticky header. A zero velocity is not horizontal.
    static func isPredominantlyHorizontal(_ velocity: CGPoint) -> Bool {
        abs(velocity.x) > abs(velocity.y)
    }

    /// Whether a page scroll view's pan may begin.
    ///
    /// While the header is visible, a vertical drag must fail here so the outer
    /// scroll view can collapse it. A downward drag at the top of a page must
    /// also fail so the outer scroll view can expand the header.
    static func pagePanShouldBegin(
        headerVisible: Bool,
        velocity: CGPoint,
        pageOffsetY: CGFloat,
        pageTopY: CGFloat,
        hasHeader: Bool = true
    ) -> Bool {
        guard hasHeader else { return true }
        if headerVisible && !isPredominantlyHorizontal(velocity) {
            return false
        }
        let pullingDown = velocity.y > epsilon && !isPredominantlyHorizontal(velocity)
        let atTop = pageOffsetY <= pageTopY + epsilon
        if pullingDown && atTop {
            return false
        }
        return true
    }

    /// Where the outer scroll view and the page should sit after a page pan
    /// has applied `pageOffsetY`, given where both were when the drag began.
    ///
    /// `pageOffsetY - pageStartY` is the finger translation the page pan
    /// applied. That translation collapses the header first, then scrolls the
    /// page; a pull-down gives any remaining distance back to the header.
    static func transferDrag(
        pageOffsetY: CGFloat,
        pageStartY: CGFloat,
        pageTopY: CGFloat,
        outerStartY: CGFloat,
        maxStickyOffset: CGFloat,
        minOuterOffset: CGFloat = 0
    ) -> (outerY: CGFloat, pageY: CGFloat) {
        guard maxStickyOffset > epsilon else {
            return (outerStartY, pageOffsetY)
        }
        let translation = pageOffsetY - pageStartY
        if translation >= 0 {
            let desiredOuter = outerStartY + translation
            if desiredOuter <= maxStickyOffset {
                return (desiredOuter, pageStartY)
            }
            return (maxStickyOffset, pageStartY + desiredOuter - maxStickyOffset)
        }
        let pageCanGive = max(0, pageStartY - pageTopY)
        let pull = -translation
        if pull <= pageCanGive {
            return (outerStartY, pageOffsetY)
        }
        let desiredOuter = outerStartY - (pull - pageCanGive)
        if desiredOuter >= minOuterOffset {
            return (desiredOuter, pageTopY)
        }
        // Fully expanded: leftover pull is a page bounce.
        return (minOuterOffset, pageTopY + (desiredOuter - minOuterOffset))
    }

    /// One continuous position for a drag that crosses the header/page boundary.
    ///
    /// `fingerDown` is how far the finger has moved down since the drag's origin.
    /// The header consumes movement until it is fully collapsed; the page consumes
    /// the rest. The mapping is 1:1 with the finger, so the handoff does not
    /// stutter the way a rubber-band transfer does.
    static func linkedOffsets(
        fingerDown: CGFloat,
        outerStartY: CGFloat,
        pageStartY: CGFloat,
        pageTopY: CGFloat,
        maxStickyOffset: CGFloat,
        minOuterOffset: CGFloat = 0
    ) -> (outerY: CGFloat, pageY: CGFloat) {
        let pageTravel = max(0, pageStartY - pageTopY)
        let combined = outerStartY + pageTravel - fingerDown
        if combined <= minOuterOffset {
            return (minOuterOffset, pageTopY)
        }
        if combined <= maxStickyOffset {
            return (combined, pageTopY)
        }
        return (maxStickyOffset, pageTopY + combined - maxStickyOffset)
    }

    /// Header offset when a pull-down first reaches the page top.
    ///
    /// The distance already past the top must move the header immediately.
    /// Dropping it makes the next pull-down hitch for a frame.
    static func outerOffsetAtPageTopTakeover(
        fingerDown: CGFloat,
        pageStartY: CGFloat,
        pageTopY: CGFloat,
        maxStickyOffset: CGFloat,
        minOuterOffset: CGFloat = 0
    ) -> CGFloat {
        let pageCanGive = max(0, pageStartY - pageTopY)
        let leftover = max(0, fingerDown - pageCanGive)
        return max(minOuterOffset, maxStickyOffset - leftover)
    }

    /// `true` when the page must be held at its top resting offset because the
    /// header is still (at least partly) visible.
    ///
    /// The outer scroll view is allowed to rubber-band past the sticky offset
    /// (native bounce); while it is *below* the sticky offset the header is
    /// visible and the page is pinned.
    static func pageMustHoldTop(outerOffsetY: CGFloat, maxStickyOffset: CGFloat) -> Bool {
        outerOffsetY < maxStickyOffset - epsilon
    }

    /// `true` when the outer scroll view must be held at the sticky offset
    /// because the current page is scrolled beyond its top.
    static func outerMustHoldSticky(
        pageOffsetY: CGFloat,
        pageTopOffsetY: CGFloat,
        outerOffsetY: CGFloat,
        maxStickyOffset: CGFloat
    ) -> Bool {
        let pageBelowTop = pageOffsetY > pageTopOffsetY + epsilon
        return pageBelowTop && abs(outerOffsetY - maxStickyOffset) > epsilon
    }

    /// Target page offset when an outer drag overscrolls past `maxStickyOffset`.
    /// Advances incrementally from the page's current offset so repeated frames
    /// after re-pinning the outer scroll view never pull the page back toward top.
    static func redirectedPageOffset(
        outerOffsetY: CGFloat,
        maxStickyOffset: CGFloat,
        pageOffsetY: CGFloat,
        pageTopY: CGFloat,
        pageMaxY: CGFloat
    ) -> CGFloat? {
        let delta = outerOffsetY - maxStickyOffset
        guard delta > epsilon, pageMaxY > pageTopY + epsilon else { return nil }
        return min(pageMaxY, max(pageTopY, pageOffsetY) + delta)
    }

    /// Directional scrollability of a nested horizontal container (carousel,
    /// orthogonal collection section, or horizontal child `UIPageViewController`).
    struct HorizontalScrollCapability: Equatable, Sendable {
        /// `true` when the container can move further as the finger drags left (`dx < 0`).
        var canScrollDraggingLeft: Bool
        /// `true` when the container can move further as the finger drags right (`dx > 0`).
        var canScrollDraggingRight: Bool

        var canScroll: Bool {
            canScrollDraggingLeft || canScrollDraggingRight
        }
    }

    /// Horizontal scroll geometry of a nested scroll view (e.g., a carousel or
    /// compositional orthogonal section) inside a page.
    struct NestedHorizontalContext: Equatable, Sendable {
        var offsetX: CGFloat
        var minOffsetX: CGFloat
        var maxOffsetX: CGFloat

        var canScrollHorizontally: Bool {
            maxOffsetX > minOffsetX + ScrollRules.epsilon
        }

        var capability: HorizontalScrollCapability {
            guard canScrollHorizontally else {
                return HorizontalScrollCapability(
                    canScrollDraggingLeft: false,
                    canScrollDraggingRight: false
                )
            }
            return HorizontalScrollCapability(
                canScrollDraggingLeft: offsetX < maxOffsetX - ScrollRules.epsilon,
                canScrollDraggingRight: offsetX > minOffsetX + ScrollRules.epsilon
            )
        }
    }

    /// Maps logical backward/forward page availability of a horizontal child
    /// `UIPageViewController` onto physical drag directions.
    static func nestedPageCapability(
        hasPrevious: Bool,
        hasNext: Bool,
        isRightToLeft: Bool = false
    ) -> HorizontalScrollCapability {
        if isRightToLeft {
            return HorizontalScrollCapability(
                canScrollDraggingLeft: hasPrevious,
                canScrollDraggingRight: hasNext
            )
        }
        return HorizontalScrollCapability(
            canScrollDraggingLeft: hasNext,
            canScrollDraggingRight: hasPrevious
        )
    }

    /// `true` when a nested horizontal container should own a horizontal drag
    /// (either because it still has room to scroll in that direction, or because
    /// no outer container can consume a drag in that direction).
    ///
    /// `dx` is the horizontal drag direction in scroll-view coordinates:
    /// negative (`dx < 0`) moves the finger left, and positive (`dx > 0`) moves
    /// the finger right.
    static func nestedHorizontalShouldConsume(
        dx: CGFloat,
        capability: HorizontalScrollCapability,
        canPageDraggingLeft: Bool,
        canPageDraggingRight: Bool
    ) -> Bool {
        guard capability.canScroll else { return false }
        if dx < -epsilon {
            if capability.canScrollDraggingLeft {
                return true
            }
            return !canPageDraggingLeft
        }
        if dx > epsilon {
            if capability.canScrollDraggingRight {
                return true
            }
            return !canPageDraggingRight
        }
        return true
    }

    static func nestedHorizontalShouldConsume(
        dx: CGFloat,
        nested: NestedHorizontalContext,
        canPageDraggingLeft: Bool,
        canPageDraggingRight: Bool
    ) -> Bool {
        nestedHorizontalShouldConsume(
            dx: dx,
            capability: nested.capability,
            canPageDraggingLeft: canPageDraggingLeft,
            canPageDraggingRight: canPageDraggingRight
        )
    }

    /// Returns the index in `chain` (ordered from innermost to outermost nested
    /// horizontal container) that should own a horizontal drag in direction `dx`,
    /// or `nil` when the outer pager should handle the swipe.
    static func innermostHorizontalOwner(
        dx: CGFloat,
        chain: [HorizontalScrollCapability],
        outerCanPageDraggingLeft: Bool,
        outerCanPageDraggingRight: Bool
    ) -> Int? {
        for index in chain.indices {
            let capability = chain[index]
            guard capability.canScroll else { continue }
            let outerChain = chain[(index + 1)...]
            let outerLeft = outerCanPageDraggingLeft || outerChain.contains { $0.canScrollDraggingLeft }
            let outerRight = outerCanPageDraggingRight || outerChain.contains { $0.canScrollDraggingRight }
            if nestedHorizontalShouldConsume(
                dx: dx,
                capability: capability,
                canPageDraggingLeft: outerLeft,
                canPageDraggingRight: outerRight
            ) {
                return index
            }
        }
        return nil
    }

    /// Target sticky state when a drag or coast finishes with snapping enabled,
    /// or `nil` when the header is already resting at `.expanded`/`.collapsed`
    /// or has no collapsible range.
    static func snapTarget(
        outerOffsetY: CGFloat,
        maxStickyOffset: CGFloat,
        minOuterOffset: CGFloat = 0,
        threshold: CGFloat
    ) -> StickyState? {
        guard maxStickyOffset > epsilon else { return nil }
        guard outerOffsetY > minOuterOffset + epsilon,
              outerOffsetY < maxStickyOffset - epsilon else {
            return nil
        }
        let clampedThreshold = min(max(threshold, 0), 1)
        let progress = max(0, outerOffsetY) / maxStickyOffset
        return progress >= clampedThreshold ? .collapsed : .expanded
    }
}
