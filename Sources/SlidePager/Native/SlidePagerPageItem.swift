#if canImport(SwiftUI)
import SwiftUI

/// One page of a native ``SlidePager``: a tab title plus its SwiftUI content.
///
/// The pager wraps `content` in its own vertical `ScrollView`, so pass plain
/// content (for example a `LazyVStack`), not a `ScrollView` or `List`.
@available(iOS 17, *)
public struct SlidePagerPageItem {
    public let id: AnyHashable
    public let title: String
    public let item: UnderlineTabBarView.TabItem?
    let content: AnyView

    public init<Content: View>(
        _ title: String,
        id: AnyHashable? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.id = id ?? AnyHashable(title)
        self.title = title
        self.item = nil
        self.content = AnyView(content())
    }

    /// A page whose tab shows an icon, badge or attributed title.
    public init<Content: View>(
        id: AnyHashable,
        item: UnderlineTabBarView.TabItem,
        @ViewBuilder content: () -> Content
    ) {
        self.id = id
        self.title = item.attributedTitle?.string ?? item.title ?? ""
        self.item = item
        self.content = AnyView(content())
    }
}

/// Builds the `[SlidePagerPageItem]` for a ``SlidePager``.
@available(iOS 17, *)
@resultBuilder
public enum SlidePagerPageBuilder {
    public static func buildArray(_ pages: [[SlidePagerPageItem]]) -> [SlidePagerPageItem] { pages.flatMap { $0 } }
    public static func buildExpression(_ page: SlidePagerPageItem) -> [SlidePagerPageItem] { [page] }
    public static func buildBlock(_ pages: [SlidePagerPageItem]...) -> [SlidePagerPageItem] { pages.flatMap { $0 } }
    public static func buildOptional(_ pages: [SlidePagerPageItem]?) -> [SlidePagerPageItem] { pages ?? [] }
    public static func buildEither(first pages: [SlidePagerPageItem]) -> [SlidePagerPageItem] { pages }
    public static func buildEither(second pages: [SlidePagerPageItem]) -> [SlidePagerPageItem] { pages }
    public static func buildLimitedAvailability(_ pages: [SlidePagerPageItem]) -> [SlidePagerPageItem] { pages }
}
#endif
