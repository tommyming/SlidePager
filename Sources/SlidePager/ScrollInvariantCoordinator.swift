import UIKit

/// Enforces the two `ScrollRules` invariants, routes pan ownership between the
/// outer scroll view and the active page, and redirects outer overscroll /
/// fallback page drags across the sticky boundary.
@MainActor
final class ScrollInvariantCoordinator {
    struct Host {
        let outerScrollView: StickyScrollView
        let handoff: HeaderHandoffCoordinator
        let observerRegistry: PageScrollObserverRegistry
        let isViewLoaded: () -> Bool
        let currentPageScrollView: () -> UIScrollView?
        let maxStickyOffset: () -> CGFloat
        let minOuterOffset: () -> CGFloat
        let attachObserversForCurrentPage: (UIScrollView) -> Void
        let updateOuterScrollsToTop: () -> Void
        let updateStickyState: (_ collapse: CGFloat, _ maxStickyOffset: CGFloat) -> Void
    }

    private var host: Host?
    private var isEnforcingInvariants = false
    private var isRedirectingOverscroll = false
    private var pendingPageOvershoot: CGFloat?

    func attach(host: Host) {
        self.host = host
    }

    func resetOvershoot() {
        pendingPageOvershoot = nil
    }

    // MARK: - Pan ownership

    func allowsOuterVerticalPan(velocity: CGPoint) -> Bool {
        guard let host else { return true }
        guard let page = host.currentPageScrollView() else { return true }
        let atTop = page.contentOffset.y <= ScrollViewMetrics.topRestingOffset(of: page) + ScrollRules.epsilon
        let pullingDown = velocity.y > ScrollRules.epsilon
        let maxSticky = host.maxStickyOffset()
        if maxSticky <= ScrollRules.epsilon {
            // Headerless pager: leave vertical pans to the page unless the
            // parent scrollView hosts a refreshControl and the user pulls down at top.
            guard host.outerScrollView.refreshControl != nil else { return false }
            return atTop && pullingDown
        }
        let collapsed = host.outerScrollView.contentOffset.y >= maxSticky - ScrollRules.epsilon
        guard collapsed else { return true }
        // Header is collapsed. A page that cannot scroll leaves vertical
        // dragging (including bounce) to the outer scroll view; otherwise
        // the page scrolls on its own unless it is at the top and pulling down.
        guard ScrollViewMetrics.pageCanScroll(page) else { return true }
        return atTop && pullingDown
    }

    func pagePanShouldBegin(for pan: UIPanGestureRecognizer) -> Bool {
        guard let host, let page = pan.view as? UIScrollView else { return true }
        let maxSticky = host.maxStickyOffset()
        let canPullDownOuter = maxSticky > ScrollRules.epsilon || host.outerScrollView.refreshControl != nil
        return ScrollRules.pagePanShouldBegin(
            headerVisible: ScrollRules.pageMustHoldTop(
                outerOffsetY: host.outerScrollView.contentOffset.y,
                maxStickyOffset: maxSticky
            ),
            velocity: pan.velocity(in: page),
            pageOffsetY: page.contentOffset.y,
            pageTopY: ScrollViewMetrics.topRestingOffset(of: page),
            hasHeader: canPullDownOuter
        )
    }

    // MARK: - Scroll observation & delegate forwarding

    func handlePageScrollViewDidChange(_ scrollView: UIScrollView, oldOffset: CGPoint?) {
        guard let host,
              host.isViewLoaded(),
              !isEnforcingInvariants,
              !host.handoff.isApplyingHandoff
        else { return }

        if scrollView === host.currentPageScrollView(), !host.handoff.isDriving {
            host.handoff.continueHeaderCoastIfPageReachedTop(scrollView)
            host.handoff.takeOverIfPageReachedTop()
        }
        if host.handoff.isDriving {
            host.handoff.applyLinkedOffsets()
            let maxSticky = host.maxStickyOffset()
            host.updateStickyState(
                min(max(0, host.outerScrollView.contentOffset.y), maxSticky),
                maxSticky
            )
            return
        }
        isEnforcingInvariants = true
        defer { isEnforcingInvariants = false }
        if scrollView === host.currentPageScrollView() {
            absorbPageDrag(scrollView, oldOffset: oldOffset)
        }
        applyInvariants()
    }

    func handleOuterScrollViewDidScroll(_ scrollView: UIScrollView) {
        guard let host,
              scrollView === host.outerScrollView,
              !host.handoff.isApplyingHandoff
        else { return }

        if host.handoff.isDriving {
            host.handoff.applyLinkedOffsets()
            let maxSticky = host.maxStickyOffset()
            host.updateStickyState(
                min(max(0, host.outerScrollView.contentOffset.y), maxSticky),
                maxSticky
            )
            return
        }
        redirectOuterOverscrollToPage()
        enforceInvariants()
    }

    func handleOuterScrollViewWillEndDragging(
        _ scrollView: UIScrollView,
        targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        guard let host, scrollView === host.outerScrollView else { return }
        // A driven handoff already placed the page on the finger. Animating an
        // extra overshoot from here is the hitch at the end of the transfer.
        // Leave bounce regions alone so UIKit springs back naturally.
        if host.handoff.isDriving || host.handoff.didDriveGesture {
            if !host.handoff.isOuterInBounceRegion() {
                targetContentOffset.pointee = scrollView.contentOffset
            }
            pendingPageOvershoot = nil
            return
        }
        // When a collapse gesture carries past the sticky point, stop the outer
        // scroll view exactly at it and hand the leftover distance to the
        // current page, so scrolling does not stop dead when the tab bar pins.
        let maxSticky = host.maxStickyOffset()
        let overshoot = targetContentOffset.pointee.y - maxSticky
        guard overshoot > ScrollRules.epsilon else { return }
        targetContentOffset.pointee.y = maxSticky
        pendingPageOvershoot = overshoot
    }

    func applyPendingOvershoot() {
        guard let host, let overshoot = pendingPageOvershoot else { return }
        pendingPageOvershoot = nil
        guard let page = host.currentPageScrollView(), page.isScrollEnabled else { return }
        let top = ScrollViewMetrics.topRestingOffset(of: page)
        let maxY = ScrollViewMetrics.maxPageOffset(of: page)
        guard maxY > top + ScrollRules.epsilon else { return }
        let base = max(top, page.contentOffset.y)
        let target = min(base + overshoot, maxY)
        page.setContentOffset(CGPoint(x: page.contentOffset.x, y: target), animated: true)
    }

    func enforceInvariants() {
        guard let host, host.isViewLoaded(), !isEnforcingInvariants else { return }
        isEnforcingInvariants = true
        defer { isEnforcingInvariants = false }
        applyInvariants()
    }

    // MARK: - Invariant & transfer helpers

    private func applyInvariants() {
        guard let host else { return }
        let maxSticky = host.maxStickyOffset()
        // The driven handoff already wrote both offsets. Pinning here would
        // fight that write and stutter at the boundary.
        if host.handoff.isDriving {
            host.updateStickyState(
                min(max(0, host.outerScrollView.contentOffset.y), maxSticky),
                maxSticky
            )
            return
        }
        if let current = host.currentPageScrollView() {
            host.attachObserversForCurrentPage(current)
        }
        host.updateOuterScrollsToTop()
        var outerY = host.outerScrollView.contentOffset.y

        // Invariant 1: while the header is visible, every mounted page sits at
        // its top resting offset — the outer scroll view owns vertical pans.
        // A page that is still tracking below its top is scrolling normally;
        // snapping it here is the "content jumps up immediately" bug.
        let headerVisible = ScrollRules.pageMustHoldTop(outerOffsetY: outerY, maxStickyOffset: maxSticky)
        if headerVisible {
            host.observerRegistry.forEachObservedScrollView { scrollView in
                let top = ScrollViewMetrics.topRestingOffset(of: scrollView)
                if (scrollView.isTracking || scrollView.isDragging),
                   scrollView.contentOffset.y > top + ScrollRules.epsilon {
                    return
                }
                ScrollViewMetrics.pinToTopIfNeeded(scrollView)
            }
        }

        // Invariant 2: while the current page is scrolled beyond its top, the
        // outer scroll view sits exactly at the sticky offset — the page owns
        // vertical pans and the tab bar stays pinned.
        if let current = host.currentPageScrollView() {
            let top = ScrollViewMetrics.topRestingOffset(of: current)
            if ScrollRules.outerMustHoldSticky(
                pageOffsetY: current.contentOffset.y,
                pageTopOffsetY: top,
                outerOffsetY: outerY,
                maxStickyOffset: maxSticky
            ) {
                ScrollViewMetrics.pin(host.outerScrollView, toY: maxSticky)
                outerY = maxSticky
            }
        }

        host.updateStickyState(min(max(0, outerY), maxSticky), maxSticky)
    }

    /// Fallback when the page pan is tracking and neither the outer pan nor
    /// `HeaderCollapsePan` is driving: transfer the drag delta to the header.
    private func absorbPageDrag(_ scrollView: UIScrollView, oldOffset: CGPoint?) {
        guard let host else { return }
        let tracking = scrollView.isTracking || scrollView.isDragging
        if !tracking {
            if host.observerRegistry.collapseDrag?.scrollView === scrollView {
                host.observerRegistry.collapseDrag = nil
            }
            return
        }
        guard !host.outerScrollView.isTracking && !host.outerScrollView.isDragging else { return }
        if pageShouldScrollNormally(host: host) { return }
        if host.handoff.collapsePan.state == .began || host.handoff.collapsePan.state == .changed { return }
        if host.observerRegistry.collapseDrag?.scrollView !== scrollView {
            host.observerRegistry.collapseDrag = PageScrollObserverRegistry.CollapseDrag(
                scrollView: scrollView,
                pageStart: oldOffset?.y ?? scrollView.contentOffset.y,
                outerStart: host.outerScrollView.contentOffset.y
            )
        }
        guard let drag = host.observerRegistry.collapseDrag else { return }
        let transferred = ScrollRules.transferDrag(
            pageOffsetY: scrollView.contentOffset.y,
            pageStartY: drag.pageStart,
            pageTopY: ScrollViewMetrics.topRestingOffset(of: scrollView),
            outerStartY: drag.outerStart,
            maxStickyOffset: host.maxStickyOffset(),
            minOuterOffset: host.minOuterOffset()
        )
        if abs(transferred.outerY - host.outerScrollView.contentOffset.y) > ScrollRules.epsilon {
            ScrollViewMetrics.pin(host.outerScrollView, toY: transferred.outerY)
        }
        if abs(transferred.pageY - scrollView.contentOffset.y) > ScrollRules.epsilon {
            ScrollViewMetrics.pin(scrollView, toY: transferred.pageY)
        }
    }

    private func pageShouldScrollNormally(host: Host) -> Bool {
        guard host.outerScrollView.contentOffset.y >= host.maxStickyOffset() - ScrollRules.epsilon else { return false }
        guard let page = host.currentPageScrollView() else { return false }
        return page.contentOffset.y > ScrollViewMetrics.topRestingOffset(of: page) + ScrollRules.epsilon
    }

    /// While the finger is down and the outer pan has carried past the sticky
    /// point, keep the tab bar pinned and give the leftover distance to the page.
    private func redirectOuterOverscrollToPage() {
        guard let host, !isRedirectingOverscroll, host.outerScrollView.isTracking else { return }
        let maxSticky = host.maxStickyOffset()
        let y = host.outerScrollView.contentOffset.y
        guard y > maxSticky + ScrollRules.epsilon else { return }
        guard let page = host.currentPageScrollView(),
              page.isScrollEnabled,
              !page.isTracking,
              !page.isDragging
        else { return }
        let top = ScrollViewMetrics.topRestingOffset(of: page)
        let maxPage = ScrollViewMetrics.maxPageOffset(of: page)
        guard let targetPageY = ScrollRules.redirectedPageOffset(
            outerOffsetY: y,
            maxStickyOffset: maxSticky,
            pageOffsetY: page.contentOffset.y,
            pageTopY: top,
            pageMaxY: maxPage
        ) else { return }
        isRedirectingOverscroll = true
        ScrollViewMetrics.pin(host.outerScrollView, toY: maxSticky)
        ScrollViewMetrics.pin(page, toY: targetPageY)
        isRedirectingOverscroll = false
    }
}
