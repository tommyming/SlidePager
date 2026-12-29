#if canImport(SwiftUI)
import CoreGraphics
import Foundation
import Observation
import SwiftUI

/// A programmatic vertical scroll request issued by ``SlidePagerModel``.
@available(iOS 17, *)
public struct ScrollCommand: Equatable, Sendable {
    public let id: UUID
    public let targetOffset: CGFloat
    public let animated: Bool

    public init(id: UUID = UUID(), targetOffset: CGFloat, animated: Bool = true) {
        self.id = id
        self.targetOffset = targetOffset
        self.animated = animated
    }
}

/// Observable state for the native SwiftUI ``SlidePager``.
///
/// Create one with `@State`, pass it to ``SlidePager``, and read its
/// properties from any view: SwiftUI tracks them through Observation.
@available(iOS 17, *)
@MainActor
@Observable
public final class SlidePagerModel {
    /// The `id` of the selected page. `nil` means the first page.
    public var selectedID: AnyHashable? {
        didSet {
            guard selectedID != oldValue, let newActive = activeID else { return }
            scheduleAlignmentIfNeeded(for: newActive)
        }
    }

    /// The collapse state of the header.
    public private(set) var stickyState: StickyState = .expanded

    /// How far the header has collapsed, in points (`0...headerHeight`).
    public private(set) var headerOffset: CGFloat = 0

    /// How far the active page is pulled past its top edge, in points.
    public private(set) var pullDistance: CGFloat = 0

    /// Fractional page position (`0` is the first page, `1` the second, ...)
    /// while the user swipes between pages.
    public private(set) var pageProgress: CGFloat = 0

    /// Latest programmatic scroll request for the active page.
    public private(set) var scrollCommand: ScrollCommand?

    /// Whether a pull-to-refresh action is currently running.
    public private(set) var isRefreshing: Bool = false

    /// Active vertical inset added by `UIRefreshControl` while refreshing.
    var refreshTopInset: CGFloat = 0

    @ObservationIgnored var headerHeight: CGFloat = 0
    @ObservationIgnored var pageIDs: [AnyHashable] = []
    @ObservationIgnored var pageOffsets: [AnyHashable: CGFloat] = [:]
    @ObservationIgnored var mountedPages: Set<AnyHashable> = []
    @ObservationIgnored var pendingAlignments: [AnyHashable: CGFloat] = [:]
    @ObservationIgnored private var baselineTopInsets: [AnyHashable: CGFloat] = [:]

    public init(selectedID: AnyHashable? = nil) {
        self.selectedID = selectedID
    }

    /// The page that currently owns the header.
    var activeID: AnyHashable? { selectedID ?? pageIDs.first }

    /// The current vertical scroll offset of the active page.
    var activePageOffset: CGFloat {
        activeID.flatMap { pageOffsets[$0] } ?? headerOffset
    }

    /// The index of the selected page.
    public var selectedIndex: Int {
        guard let activeID, let index = pageIDs.firstIndex(of: activeID) else { return 0 }
        return index
    }

    /// Selects a page, optionally animating the scroll.
    public func select(_ id: AnyHashable, animated: Bool = true) {
        guard pageIDs.isEmpty || pageIDs.contains(id) else { return }
        if animated {
            withAnimation(.snappy) { selectedID = id }
        } else {
            selectedID = id
        }
    }

    /// Requests that the active page scroll to its top resting offset (expanding the header).
    public func scrollToTop(animated: Bool = true) {
        pendingAlignments.removeAll()
        scrollCommand = ScrollCommand(id: UUID(), targetOffset: 0, animated: animated)
    }

    /// Requests that the active page scroll to match `state`.
    public func setStickyState(_ state: StickyState, animated: Bool = true) {
        pendingAlignments.removeAll()
        let clampedProgress = min(max(0, state.progress), 1)
        scrollCommand = ScrollCommand(
            id: UUID(),
            targetOffset: clampedProgress * headerHeight,
            animated: animated
        )
    }

    /// Scrolls the active page to a specific offset (used by direct header drags).
    func scrollActivePage(to targetOffset: CGFloat, animated: Bool) {
        pendingAlignments.removeAll()
        scrollCommand = ScrollCommand(id: UUID(), targetOffset: max(0, targetOffset), animated: animated)
    }

    func performRefresh(_ action: @MainActor @Sendable () async -> Void) async {
        isRefreshing = true
        defer {
            isRefreshing = false
            refreshTopInset = 0
        }
        await action()
    }

    func syncConfiguration(headerHeight: CGFloat, pageIDs: [AnyHashable]) {
        let resolvedHeight = max(0, headerHeight)
        if self.headerHeight != resolvedHeight { self.headerHeight = resolvedHeight }
        if self.pageIDs != pageIDs {
            self.pageIDs = pageIDs
            let validIDs = Set(pageIDs)
            pageOffsets = pageOffsets.filter { validIDs.contains($0.key) }
            mountedPages = mountedPages.intersection(validIDs)
            pendingAlignments = pendingAlignments.filter { validIDs.contains($0.key) }
            baselineTopInsets = baselineTopInsets.filter { validIDs.contains($0.key) }
        }
        if let selectedID, !pageIDs.contains(selectedID) {
            self.selectedID = pageIDs.first
            pageProgress = CGFloat(selectedIndex)
        }
        let baseOffset = activeID.flatMap { pageOffsets[$0] } ?? headerOffset
        let clampedOffset = min(max(0, baseOffset), resolvedHeight)
        if headerOffset != clampedOffset { headerOffset = clampedOffset }
        let resolvedState = StickyState.resolve(collapse: clampedOffset, maxStickyOffset: resolvedHeight)
        if resolvedState != stickyState { stickyState = resolvedState }
    }

    func pageDidAppear(id: AnyHashable) -> CGFloat? {
        let target = pendingAlignments[id] ?? alignmentTarget(for: id)
        mountedPages.insert(id)
        if let target {
            pendingAlignments[id] = target
        } else {
            pendingAlignments.removeValue(forKey: id)
        }
        return target
    }

    func pageDidDisappear(id: AnyHashable) {
        mountedPages.remove(id)
        pendingAlignments.removeValue(forKey: id)
    }

    func pageDidBeginUserInteraction(id: AnyHashable) {
        pendingAlignments.removeValue(forKey: id)
    }

    func pendingAlignmentTarget(for id: AnyHashable, maxScrollableY: CGFloat?) -> CGFloat? {
        guard let expected = pendingAlignments[id] else { return nil }
        if let maxScrollableY {
            guard maxScrollableY > ScrollRules.epsilon || expected <= ScrollRules.epsilon else {
                return nil
            }
            return min(expected, maxScrollableY)
        }
        return expected
    }

    func pageDidScroll(id: AnyHashable, y: CGFloat, topInset: CGFloat = 0, maxScrollableY: CGFloat? = nil) {
        if isRefreshing {
            let baseline = baselineTopInsets[id] ?? 0
            let extraInset = max(0, topInset - baseline)
            if id == activeID, abs(extraInset - refreshTopInset) > 0.5 {
                refreshTopInset = extraInset
            }
        } else {
            baselineTopInsets[id] = topInset
            if id == activeID, refreshTopInset != 0 {
                refreshTopInset = 0
            }
        }

        if let expected = pendingAlignments[id] {
            let reachable = maxScrollableY.map { min(expected, $0) } ?? expected
            let satisfied = abs(y - reachable) <= 1.0
                || (expected >= headerHeight - ScrollRules.epsilon && y >= reachable - 1.0)
            if satisfied {
                pendingAlignments.removeValue(forKey: id)
            } else {
                return
            }
        }

        mountedPages.insert(id)
        pageOffsets[id] = y
        guard id == activeID else { return }
        apply(y: y)
    }

    private func scheduleAlignmentIfNeeded(for id: AnyHashable) {
        guard headerHeight > ScrollRules.epsilon else { return }
        let isMounted = mountedPages.contains(id)
        if !isMounted {
            if headerOffset >= headerHeight - ScrollRules.epsilon,
               let saved = pageOffsets[id],
               saved >= headerHeight - ScrollRules.epsilon {
                pendingAlignments[id] = saved
            } else if headerOffset > ScrollRules.epsilon {
                pendingAlignments[id] = headerOffset
            }
            return
        }
        let current = pageOffsets[id] ?? 0
        if headerOffset < headerHeight - ScrollRules.epsilon {
            if abs(current - headerOffset) > ScrollRules.epsilon {
                pendingAlignments[id] = headerOffset
            }
        } else if current < headerHeight - ScrollRules.epsilon {
            pendingAlignments[id] = headerHeight
        }
    }

    func updateProgress(_ progress: CGFloat) {
        guard progress.isFinite else { return }
        if abs(progress - pageProgress) > 0.0005 { pageProgress = progress }
    }

    func syncSelectionFromProgress() {
        guard !pageIDs.isEmpty, pageProgress.isFinite else { return }
        let index = min(max(0, Int(pageProgress.rounded())), pageIDs.count - 1)
        let targetID = pageIDs[index]
        if selectedID != targetID {
            selectedID = targetID
        }
    }

    private func apply(y: CGFloat) {
        let collapse = min(max(0, y), headerHeight)
        if abs(collapse - headerOffset) > 0.01 { headerOffset = collapse }
        let pull = max(0, -y)
        if abs(pull - pullDistance) > 0.01 { pullDistance = pull }
        let state = StickyState.resolve(collapse: collapse, maxStickyOffset: headerHeight)
        if state != stickyState { stickyState = state }
    }

    /// The offset a page must be scrolled to so its content lines up with the
    /// header, or `nil` if it already does.
    func alignmentTarget(for id: AnyHashable) -> CGFloat? {
        if let pending = pendingAlignments[id] {
            return pending
        }
        if id == activeID {
            guard !mountedPages.contains(id) else { return nil }
            if headerOffset >= headerHeight - ScrollRules.epsilon,
               let saved = pageOffsets[id],
               saved >= headerHeight - ScrollRules.epsilon {
                return saved
            }
            return headerOffset > ScrollRules.epsilon ? headerOffset : nil
        }
        let offset = pageOffsets[id] ?? 0
        if headerOffset < headerHeight - ScrollRules.epsilon {
            return abs(offset - headerOffset) > ScrollRules.epsilon ? headerOffset : nil
        }
        return offset < headerHeight - ScrollRules.epsilon ? headerHeight : nil
    }
}
#endif
