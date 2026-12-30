# Getting started with SwiftUI

Build a sticky-header pager in native SwiftUI on iOS 17 and later with ``SlidePager`` and ``SlidePagerModel``.

## Create a native pager

Store a ``SlidePagerModel`` in `@State` and declare pages with ``SlidePagerPageItem``.

```swift
import SlidePager
import SwiftUI

struct ProfileScreen: View {
    @State private var model = SlidePagerModel()

    var body: some View {
        SlidePager(
            model: model,
            headerHeight: 220,
            onRefresh: { await reloadProfile() }
        ) {
            ProfileHeaderView()
        } pages: {
            SlidePagerPageItem("Posts") {
                LazyVStack {
                    ForEach(0..<40, id: \.self) { row in
                        Text("Post \(row)")
                    }
                }
            }
            SlidePagerPageItem("Media") {
                MediaGridContent()
            }
        }
    }
}
```

Pass plain content such as `LazyVStack`, `LazyVGrid`, or `VStack` inside ``SlidePagerPageItem``. Do not nest a vertical `ScrollView` or `List`, because ``SlidePager`` provides each page's vertical scroll container.

## Configure tabs and headerless mode

Omit the `header` closure to pin the tab bar immediately with no header. Use ``SlidePagerPageItem/init(id:item:content:)`` with ``UnderlineTabBarView/TabItem`` to display icons, badges, or attributed titles in the tab bar.

## Drive and observe state

Read ``SlidePagerModel/selectedID``, ``SlidePagerModel/selectedIndex``, ``SlidePagerModel/stickyState``, ``SlidePagerModel/headerOffset``, ``SlidePagerModel/pullDistance``, ``SlidePagerModel/pageProgress``, and ``SlidePagerModel/isRefreshing`` directly in any SwiftUI view.

Call these methods on ``SlidePagerModel`` to control the pager programmatically:

- ``SlidePagerModel/select(_:animated:)`` switches the active page.
- ``SlidePagerModel/scrollToTop(animated:)`` scrolls the active page to its resting top offset and expands the header.
- ``SlidePagerModel/setStickyState(_:animated:)`` moves the header to ``StickyState/expanded``, ``StickyState/collapsed``, or ``StickyState/partiallyCollapsed(progress:)``.

## Support iOS 15 and iOS 16

For deployment targets below iOS 17, or to mix UIKit `UIViewController` tabs with SwiftUI views, use ``SlidePagerView`` and ``SlidePagerTab``. On iOS 17 and later, ``SlidePagerView`` is deprecated in favor of ``SlidePager``.
