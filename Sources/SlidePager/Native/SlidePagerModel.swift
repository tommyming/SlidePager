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
    public var selectedID: AnyHashable?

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

    @ObservationIgnored var headerHeight: CGFloat = 0
    @ObservationIgnored var pageIDs: [AnyHashable] = []
    @ObservationIgnored var pageOffsets: [AnyHashable: CGFloat] = [:]

    public init(selectedID: AnyHashable? = nil) {
        self.selectedID = selectedID
    }

    /// The page that currently owns the header.
    var activeID: AnyHashable? { selectedID ?? pageIDs.first }

    /// The index of the selected page.
    public var selectedIndex: Int {
        guard let activeID, let index = pageIDs.firstIndex(of: activeID) else { return 0 }
        return index
    }

    /// Selects a page, optionally animating the scroll.
    public func select(_ id: AnyHashable, animated: Bool = true) {
        if animated {
            withAnimation(.snappy) { selectedID = id }
        } else {
            selectedID = id
        }
    }

    /// Requests that the active page scroll to its top resting offset (expanding the header).
    public func scrollToTop(animated: Bool = true) {
        scrollCommand = ScrollCommand(id: UUID(), targetOffset: 0, animated: animated)
    }

    /// Requests that the active page scroll to match `state`.
    public func setStickyState(_ state: StickyState, animated: Bool = true) {
        let clampedProgress = min(max(0, state.progress), 1)
        scrollCommand = ScrollCommand(
            id: UUID(),
            targetOffset: clampedProgress * headerHeight,
            animated: animated
        )
    }

    func syncConfiguration(headerHeight: CGFloat, pageIDs: [AnyHashable]) {
        let resolvedHeight = max(0, headerHeight)
        if self.headerHeight != resolvedHeight { self.headerHeight = resolvedHeight }
        if self.pageIDs != pageIDs {
            self.pageIDs = pageIDs
            let validIDs = Set(pageIDs)
            pageOffsets = pageOffsets.filter { validIDs.contains($0.key) }
        }
        if let selectedID, !pageIDs.contains(selectedID) {
            self.selectedID = pageIDs.first
        }
        let clampedOffset = min(max(0, headerOffset), resolvedHeight)
        if headerOffset != clampedOffset { headerOffset = clampedOffset }
        let resolvedState = StickyState.resolve(collapse: clampedOffset, maxStickyOffset: resolvedHeight)
        if resolvedState != stickyState { stickyState = resolvedState }
    }

    func pageDidScroll(id: AnyHashable, y: CGFloat) {
        pageOffsets[id] = y
        guard id == activeID else { return }
        apply(y: y)
    }

    func updateProgress(_ progress: CGFloat) {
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

    /// The offset an inactive page must be scrolled to so its content lines up
    /// with the header, or `nil` if it already does.
    func alignmentTarget(for id: AnyHashable) -> CGFloat? {
        guard id != activeID else { return nil }
        let offset = pageOffsets[id] ?? 0
        if headerOffset < headerHeight - ScrollRules.epsilon {
            return abs(offset - headerOffset) > ScrollRules.epsilon ? headerOffset : nil
        }
        return offset < headerHeight - ScrollRules.epsilon ? headerHeight : nil
    }
}
#endif
