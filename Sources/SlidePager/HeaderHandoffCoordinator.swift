import UIKit

/// Drives seamless header↔page vertical handoffs (`HeaderCollapsePan`) and
/// post-flick `CADisplayLink` coasting using an explicit state machine.
@MainActor
final class HeaderHandoffCoordinator {
    struct Origin: Equatable {
        var outerY: CGFloat
        var pageY: CGFloat
        var translationY: CGFloat
    }

    struct CoastSession {
        var origin: Origin
        var velocity: CGFloat
        var startTime: CFTimeInterval
        var lastMovementTime: CFTimeInterval
        var extraFingerDown: CGFloat
        let displayLink: CADisplayLink
    }

    /// Explicit state machine replacing loose handoff/coasting booleans.
    enum State {
        case idle
        /// Pan began while a scrolled page owns vertical scrolling; watching
        /// for the page to reach its top so the header can take over smoothly.
        case tracking(origin: Origin)
        /// Pan is actively writing both outer and page offsets 1:1.
        case driving(origin: Origin)
        /// `CADisplayLink` is coasting after finger lift or page-top flick handoff.
        case coasting(CoastSession)
    }

    private struct DecelSample {
        weak var scrollView: UIScrollView?
        var offsetY: CGFloat
        var time: CFTimeInterval
    }

    struct Host {
        let outerScrollView: StickyScrollView
        let referenceView: () -> UIView?
        let currentPageScrollView: () -> UIScrollView?
        let maxStickyOffset: () -> CGFloat
        let minOuterOffset: () -> CGFloat
        let onPanBegan: () -> Void
        let onPanEnded: () -> Void
        let onGestureFinished: () -> Void
    }

    let collapsePan = HeaderCollapsePan(target: nil, action: nil)

    private(set) var state: State = .idle
    private(set) var didDriveGesture = false
    private(set) var isApplyingHandoff = false

    private var suspendedPageBounces: (scrollView: UIScrollView, bounces: Bool)?
    private var lastDecelSample: DecelSample?
    private var host: Host?
    nonisolated(unsafe) private var activeDisplayLink: CADisplayLink?

    private lazy var coastBox: CoastBox = {
        let box = CoastBox()
        box.owner = self
        return box
    }()

    var isDriving: Bool {
        switch state {
        case .driving, .coasting: return true
        case .idle, .tracking: return false
        }
    }

    var isCoasting: Bool {
        if case .coasting = state { return true }
        return false
    }

    deinit {
        guard let link = activeDisplayLink else { return }
        if Thread.isMainThread {
            link.invalidate()
        } else {
            DispatchQueue.main.async {
                link.invalidate()
            }
        }
    }

    func attach(to pageHostView: UIView, host: Host) {
        self.host = host
        collapsePan.addTarget(self, action: #selector(collapsePanChanged(_:)))
        collapsePan.onTouchDown = { [weak self] in
            guard let self, self.isCoasting else { return }
            self.stopCoast()
        }
        pageHostView.addGestureRecognizer(collapsePan)
    }

    func outerScrollViewWillBeginDragging() {
        stopCoast()
        resetDecelTracking()
        // A handoff from an earlier gesture must not cancel this one's
        // deceleration. Keep the flag when this same gesture is already driving.
        if collapsePan.state != .began && collapsePan.state != .changed {
            didDriveGesture = false
        }
    }

    func resetDecelTracking() {
        lastDecelSample = nil
    }

    func resetDecelTracking(ifMatching scrollView: AnyObject?) {
        if let sample = lastDecelSample, sample.scrollView === scrollView {
            lastDecelSample = nil
        }
    }

    func suspendPageBounces() {
        guard suspendedPageBounces == nil, let page = host?.currentPageScrollView() else { return }
        suspendedPageBounces = (page, page.bounces)
        page.bounces = false
    }

    func restorePageBounces() {
        if let suspended = suspendedPageBounces {
            suspended.scrollView.bounces = suspended.bounces
            suspendedPageBounces = nil
        }
    }

    func stopCoast(endingPan: Bool = true) {
        if case .coasting(let session) = state {
            session.displayLink.invalidate()
            activeDisplayLink = nil
            state = .idle
        }
        if endingPan {
            endCollapsePan()
        }
    }

    func endCollapsePan() {
        if case .coasting(let session) = state {
            session.displayLink.invalidate()
            activeDisplayLink = nil
        }
        restorePageBounces()
        state = .idle
        host?.onPanEnded()
    }

    func isOuterInBounceRegion() -> Bool {
        guard let host else { return false }
        let y = host.outerScrollView.contentOffset.y
        let minOuter = host.minOuterOffset()
        if y < minOuter - ScrollRules.epsilon { return true }
        let pageScrollable = host.currentPageScrollView().map { ScrollViewMetrics.pageCanScroll($0) } ?? false
        return !pageScrollable && y > host.maxStickyOffset() + ScrollRules.epsilon
    }

    // MARK: - Pan handling

    @objc private func collapsePanChanged(_ pan: UIPanGestureRecognizer) {
        guard let host, let reference = host.referenceView() else { return }
        switch pan.state {
        case .began:
            stopCoast(endingPan: false)
            resetDecelTracking()
            host.onPanBegan()
            // The previous gesture may have suspended bouncing and marked a
            // handoff. This gesture starts clean; it sets those again only if
            // it actually drives the header.
            restorePageBounces()
            didDriveGesture = false
            // With no header there is no sticky boundary to coordinate; leave
            // vertical scrolling and rubber-band bouncing entirely to UIKit.
            let maxSticky = host.maxStickyOffset()
            guard maxSticky > ScrollRules.epsilon else {
                endCollapsePan()
                return
            }
            // Translation is read in the container view, not the page host. The
            // page host moves as the header collapses, so a translation in that
            // view stays near zero and the header never moves.
            let outerY = host.outerScrollView.contentOffset.y
            let page = host.currentPageScrollView()
            let pageY = page?.contentOffset.y ?? 0
            let origin = Origin(
                outerY: outerY,
                pageY: pageY,
                translationY: pan.translation(in: reference).y
            )
            let top = page.map { ScrollViewMetrics.topRestingOffset(of: $0) } ?? 0
            let headerVisible = outerY < maxSticky - ScrollRules.epsilon
            let pageAtTop = pageY <= top + ScrollRules.epsilon
            // Drive from the first pixel when the header is in the gesture.
            // A scrolled page keeps its own scroll view until it actually hits the top.
            if headerVisible || pageAtTop {
                state = .driving(origin: origin)
                didDriveGesture = true
                suspendPageBounces()
            } else {
                state = .tracking(origin: origin)
            }
        case .changed:
            guard case .tracking = state else {
                guard case .driving = state else { return }
                let translation = pan.translation(in: reference)
                if abs(translation.x) > abs(translation.y), abs(translation.x) > 8 {
                    collapsePan.cancelForPaging()
                    endCollapsePan()
                    return
                }
                applyLinkedOffsets()
                return
            }
            let translation = pan.translation(in: reference)
            if abs(translation.x) > abs(translation.y), abs(translation.x) > 8 {
                collapsePan.cancelForPaging()
                endCollapsePan()
                return
            }
            if takeOverIfPageReachedTop() {
                applyLinkedOffsets()
            }
        case .ended:
            let velocityY = pan.velocity(in: reference).y
            if case .driving = state {
                if !isOuterInBounceRegion(), abs(velocityY) >= ScrollRules.minimumCoastSpeed {
                    startCoast(fingerVelocity: velocityY)
                } else {
                    endCollapsePan()
                    host.onGestureFinished()
                }
            } else {
                endCollapsePan()
            }
        case .cancelled, .failed:
            stopCoast()
        default:
            break
        }
    }

    /// `true` when a pull-down has brought a scrolled page to its top, and this
    /// pan should take over so the header continues at the same finger speed.
    @discardableResult
    func takeOverIfPageReachedTop() -> Bool {
        guard case .tracking(let origin) = state,
              let host,
              let reference = host.referenceView(),
              let page = host.currentPageScrollView()
        else { return false }
        let maxSticky = host.maxStickyOffset()
        let top = ScrollViewMetrics.topRestingOffset(of: page)
        let startedCollapsed = origin.outerY >= maxSticky - ScrollRules.epsilon
        let startedScrolled = origin.pageY > top + ScrollRules.epsilon
        guard startedCollapsed, startedScrolled else { return false }
        guard page.contentOffset.y <= top + ScrollRules.epsilon else { return false }
        let currentTranslation = collapsePan.translation(in: reference).y
        let fingerDown = currentTranslation - origin.translationY
        guard fingerDown > ScrollRules.epsilon else { return false }
        // The page has already consumed the drag up to its top. Keep the
        // distance past that top, or the header waits a frame and the scroll
        // hitches on the next pull-down.
        let newOrigin = Origin(
            outerY: ScrollRules.outerOffsetAtPageTopTakeover(
                fingerDown: fingerDown,
                pageStartY: origin.pageY,
                pageTopY: top,
                maxStickyOffset: maxSticky,
                minOuterOffset: host.minOuterOffset()
            ),
            pageY: top,
            translationY: currentTranslation
        )
        state = .driving(origin: newOrigin)
        didDriveGesture = true
        suspendPageBounces()
        applyLinkedOffsets()
        return true
    }

    // MARK: - Coasting

    /// Continues a header drag after the finger lifts, with the same decay
    /// `UIScrollView` uses. Positive velocity moves the finger down (header opens).
    func startCoast(fingerVelocity: CGFloat) {
        guard let host, abs(fingerVelocity) >= ScrollRules.minimumCoastSpeed else {
            endCollapsePan()
            return
        }
        stopCoast(endingPan: false)
        // Snapshot the settled start point so a new touch resetting the pan's
        // translation cannot jerk the header or page backwards mid-coast.
        let snapshot = Origin(
            outerY: host.outerScrollView.contentOffset.y,
            pageY: host.currentPageScrollView()?.contentOffset.y ?? 0,
            translationY: 0
        )
        let link = CADisplayLink(target: coastBox, selector: #selector(CoastBox.tick(_:)))
        link.add(to: .main, forMode: .common)
        activeDisplayLink = link
        didDriveGesture = true
        let now = CACurrentMediaTime()
        state = .coasting(
            CoastSession(
                origin: snapshot,
                velocity: fingerVelocity,
                startTime: now,
                lastMovementTime: now,
                extraFingerDown: 0,
                displayLink: link
            )
        )
    }

    fileprivate func coastTick(_ link: CADisplayLink) {
        guard let host, case .coasting(var session) = state else {
            stopCoast()
            return
        }
        let now = max(session.startTime, link.timestamp)
        let time = CGFloat(now - session.startTime)
        let rate = host.outerScrollView.decelerationRate.rawValue
        session.extraFingerDown = ScrollRules.coastDistance(
            velocity: session.velocity,
            decelerationRate: rate,
            time: time
        )
        state = .coasting(session)
        let beforeOuter = host.outerScrollView.contentOffset.y
        let beforePage = host.currentPageScrollView()?.contentOffset.y ?? beforeOuter
        applyLinkedOffsets()
        let movedOuter = abs(host.outerScrollView.contentOffset.y - beforeOuter) >= 0.01
        let movedPage = abs((host.currentPageScrollView()?.contentOffset.y ?? beforePage) - beforePage) >= 0.01
        if movedOuter || movedPage {
            session.lastMovementTime = now
            state = .coasting(session)
        }
        let speed = abs(ScrollRules.coastSpeed(velocity: session.velocity, decelerationRate: rate, time: time))
        let stuck = (now - session.lastMovementTime) > 0.05
        if speed < ScrollRules.minimumCoastSpeed || stuck {
            stopCoast()
            host.onGestureFinished()
        }
    }

    /// A page flick that reaches the top keeps going, opening the header.
    func continueHeaderCoastIfPageReachedTop(_ page: UIScrollView) {
        guard page.isDecelerating else {
            resetDecelTracking(ifMatching: page)
            return
        }
        guard let host, host.maxStickyOffset() > ScrollRules.epsilon else { return }
        guard !isDriving else { return }
        if lastDecelSample?.scrollView !== page {
            lastDecelSample = nil
        }
        let top = ScrollViewMetrics.topRestingOffset(of: page)
        let now = CACurrentMediaTime()
        guard page.contentOffset.y <= top + ScrollRules.epsilon else {
            lastDecelSample = DecelSample(scrollView: page, offsetY: page.contentOffset.y, time: now)
            return
        }
        guard host.outerScrollView.contentOffset.y >= host.maxStickyOffset() - ScrollRules.epsilon else { return }
        guard let previous = lastDecelSample else {
            lastDecelSample = DecelSample(scrollView: page, offsetY: page.contentOffset.y, time: now)
            return
        }
        lastDecelSample = DecelSample(scrollView: page, offsetY: page.contentOffset.y, time: now)
        guard let fingerVelocity = ScrollRules.derivedCoastVelocity(
            previousOffsetY: previous.offsetY,
            currentOffsetY: page.contentOffset.y,
            deltaTime: CGFloat(now - previous.time)
        ) else { return }
        resetDecelTracking()
        isApplyingHandoff = true
        page.setContentOffset(CGPoint(x: page.contentOffset.x, y: top), animated: false)
        isApplyingHandoff = false
        suspendPageBounces()
        startCoast(fingerVelocity: fingerVelocity)
    }

    /// Writes both offsets from the finger or active coast. Called on every move
    /// and again after either scroll view writes, so a rubber-band cannot flash through.
    func applyLinkedOffsets() {
        guard !isApplyingHandoff, let host else { return }
        let origin: Origin
        let fingerDown: CGFloat
        let coasting: Bool
        switch state {
        case .driving(let currentOrigin):
            guard let reference = host.referenceView() else { return }
            origin = currentOrigin
            fingerDown = collapsePan.translation(in: reference).y - currentOrigin.translationY
            coasting = false
        case .coasting(let session):
            origin = session.origin
            fingerDown = session.extraFingerDown
            coasting = true
        case .idle, .tracking:
            return
        }

        isApplyingHandoff = true
        defer { isApplyingHandoff = false }

        let maxSticky = host.maxStickyOffset()
        let minOuter = host.minOuterOffset()
        let page = host.currentPageScrollView()
        let top = page.map { ScrollViewMetrics.topRestingOffset(of: $0) } ?? 0
        let pageTravel = max(0, origin.pageY - top)
        let combined = origin.outerY + pageTravel - fingerDown
        var linked = ScrollRules.linkedOffsets(
            fingerDown: fingerDown,
            outerStartY: origin.outerY,
            pageStartY: origin.pageY,
            pageTopY: top,
            maxStickyOffset: maxSticky,
            minOuterOffset: minOuter
        )
        let pageScrollable = page.map { ScrollViewMetrics.pageCanScroll($0) } ?? false
        if let page {
            let maxPage = pageScrollable ? ScrollViewMetrics.maxPageOffset(of: page) : top
            linked.pageY = min(max(top, linked.pageY), max(top, maxPage))
        }
        // Preserve native rubber-band bounce at the outer top (fully expanded)
        // and outer bottom (collapsed on a page that cannot scroll).
        let preserveTopBounce = !coasting && combined < minOuter && host.outerScrollView.isTracking
        let preserveBottomBounce = !coasting && combined > maxSticky && !pageScrollable && host.outerScrollView.isTracking
        let writeThreshold: CGFloat = coasting ? 0.01 : ScrollRules.epsilon
        if !preserveTopBounce, !preserveBottomBounce,
           abs(linked.outerY - host.outerScrollView.contentOffset.y) > writeThreshold {
            ScrollViewMetrics.pin(host.outerScrollView, toY: linked.outerY)
        }
        if let page, abs(linked.pageY - page.contentOffset.y) > writeThreshold {
            ScrollViewMetrics.pin(page, toY: linked.pageY)
        }
    }
}

/// Display-link target that does not retain the coordinator.
/// The link is added to the main run loop, so `tick` is already on the main actor.
@MainActor
private final class CoastBox: NSObject {
    weak var owner: HeaderHandoffCoordinator?

    @objc func tick(_ link: CADisplayLink) {
        owner?.coastTick(link)
    }
}
