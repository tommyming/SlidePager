#if canImport(SwiftUI)
import SwiftUI

/// Reports a scroll view's offset: through `onScrollGeometryChange` on iOS 18
/// and through a coordinate-space preference on iOS 17.
@available(iOS 17, *)
private struct OffsetPreferenceKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

@available(iOS 17, *)
private struct ProgressPreferenceKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

@available(iOS 17, *)
enum SlidePagerCoordinateSpace {
    static let page = "SlidePager.page"
    static let pager = "SlidePager.pager"
}

@available(iOS 17, *)
private struct VerticalScrollSample: Equatable {
    let offset: CGFloat
    let topInset: CGFloat
    let maxScrollableY: CGFloat?
}

@available(iOS 17, *)
extension View {
    /// Calls `action` with a vertical scroll view's offset (`0` at rest), top content inset,
    /// and maximum scrollable Y offset when known (iOS 18+).
    /// Apply to the `ScrollView`; `verticalOffsetMarker` must be applied to its content.
    @ViewBuilder
    func trackVerticalOffset(_ action: @escaping @MainActor (CGFloat, CGFloat, CGFloat?) -> Void) -> some View {
        if #available(iOS 18, *) {
            onScrollGeometryChange(for: VerticalScrollSample.self) { geometry in
                let maxY = max(
                    0,
                    geometry.contentSize.height + geometry.contentInsets.top + geometry.contentInsets.bottom
                        - geometry.containerSize.height
                )
                return VerticalScrollSample(
                    offset: geometry.contentOffset.y + geometry.contentInsets.top,
                    topInset: geometry.contentInsets.top,
                    maxScrollableY: geometry.contentSize.height > 0 ? maxY : nil
                )
            } action: { _, sample in
                action(sample.offset, sample.topInset, sample.maxScrollableY)
            }
        } else {
            coordinateSpace(name: SlidePagerCoordinateSpace.page)
                .onPreferenceChange(OffsetPreferenceKey.self) { offset in
                    MainActor.assumeIsolated { action(offset, 0, nil) }
                }
        }
    }

    /// iOS 17 fallback marker for ``trackVerticalOffset(_:)``: reports the
    /// content's position inside the page scroll view.
    @ViewBuilder
    func verticalOffsetMarker() -> some View {
        if #available(iOS 18, *) {
            self
        } else {
            background(
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: OffsetPreferenceKey.self,
                        value: -proxy.frame(in: .named(SlidePagerCoordinateSpace.page)).minY
                    )
                }
            )
        }
    }

    /// Calls `action` with the horizontal page progress (`offset / pageWidth`).
    @ViewBuilder
    func trackPageProgress(pageWidth: CGFloat, _ action: @escaping @MainActor (CGFloat) -> Void) -> some View {
        if #available(iOS 18, *) {
            onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.x / max(geometry.containerSize.width, 1)
            } action: { _, progress in
                action(progress)
            }
        } else {
            coordinateSpace(name: SlidePagerCoordinateSpace.pager)
                .onPreferenceChange(ProgressPreferenceKey.self) { offset in
                    MainActor.assumeIsolated { action(offset / max(pageWidth, 1)) }
                }
        }
    }

    @ViewBuilder
    func pageProgressMarker() -> some View {
        if #available(iOS 18, *) {
            self
        } else {
            background(
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: ProgressPreferenceKey.self,
                        value: -proxy.frame(in: .named(SlidePagerCoordinateSpace.pager)).minX
                    )
                }
            )
        }
    }
}
#endif
