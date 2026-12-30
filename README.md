# SlidePager

[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Ftommyming%2FSlidePager%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/tommyming/SlidePager)
[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Ftommyming%2FSlidePager%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/tommyming/SlidePager)

A sticky-header pager container for **UIKit (iOS 15+)** and **native SwiftUI (iOS 17+)** with three coordinated parts: a collapsible header, a sticky tab bar, and horizontally swipable pages.

```
┌──────────────────────────┐
│  Header (collapses)      │   scrolls out of view on vertical drag
│  Tab bar (sticky)        │   pins below the top safe-area inset
│  Page 1 | Page 2 | …     │   horizontal swipe paging
└──────────────────────────┘
```

While the header is visible, vertical drags collapse it. Once the tab bar pins, vertical drags scroll the active page. Horizontal swipes stay dedicated to paging.

**Requirements:** iOS 15+ (UIKit & `SlidePagerView`) · iOS 17+ (native SwiftUI `SlidePager`) · Swift 6+ · Zero dependencies · [API Documentation](https://swiftpackageindex.com/tommyming/SlidePager/~/documentation/slidepager)

| Entry point | Framework & iOS | When to use |
|---|---|---|
| `SlidePagerViewController` | UIKit, iOS 15+ | Full-featured UIKit container hosting `UIViewController` pages. |
| `SlidePager` + `SlidePagerModel` | Native SwiftUI, iOS 17+ | Pure SwiftUI paging and `@Observable` state with no UIKit bridging. |
| `SlidePagerView` | SwiftUI wrapper, iOS 15–16 | `UIViewControllerRepresentable` wrapper for iOS 15–16 or mixing UIKit pages (deprecated on iOS 17+). |

## Installation

**Xcode:** File → Add Package Dependencies… → `https://github.com/tommyming/SlidePager`

**Package.swift:**

```swift
dependencies: [
    .package(url: "https://github.com/tommyming/SlidePager", from: "1.6.0"),
],
targets: [
    .target(
        name: "YourTarget",
        dependencies: [
            .product(name: "SlidePager", package: "SlidePager"),
        ]
    ),
]
```

## UIKit

```swift
import SlidePager

let posts = PostsPage()
posts.title = "Posts"
let media = MediaPage()
media.title = "Media"

let pager = SlidePagerViewController(
    header: ProfileHeaderView(), // any UIView, or nil for headerless mode
    headerHeight: 220,           // explicit height, or nil for Auto Layout fitting size
    tabBar: UnderlineTabBarView(titles: []),
    pages: [posts, media]
)
pager.delegate = self

navigationController?.pushViewController(pager, animated: true)
```

Scrollable pages (`UITableView`, `UICollectionView`, or `UIScrollView`) conform to `SlidePagerPage`. SlidePager never replaces your scroll view's `delegate` or content insets:

```swift
final class PostsPage: UIViewController, SlidePagerPage {
    let tableView = UITableView()
    var pageScrollView: UIScrollView? { tableView }
}
```

- **Static & lazy pages:** Omit `SlidePagerPage` for non-scrolling views (vertical drags still collapse and expand the header), or return `nil` from `pageScrollView` until loaded.
- **Headers:** Supports explicit or Auto Layout heights, live `updateHeaderHeight(_:animated:)`, `minimumHeaderHeight`, `stretchesHeaderOnPullDown`, `headerSnapBehavior`, headerless mode (`header: nil`), and pull-to-refresh via `pager.scrollView.refreshControl`.
- **Tab bars:** `UnderlineTabBarView` is `open` and supports `.leading` (scrollable) or `.fillEqually` layouts, underline sizing modes, Dynamic Type, and `UnderlineTabBarView.TabItem` (icons, badges, attributed titles).
- **Subclassing & observing:** `SlidePagerViewController` is `open` with a zero-argument `init()` for configuring in `viewDidLoad()`. Implement any optional method on `SlidePagerDelegate` to observe tab switches, `StickyState` progress, and outer scroll events.
- **Nested horizontal scrolling:** Embedded carousels, orthogonal collection sections, and horizontal `.scroll` child `UIPageViewController` tabs consume horizontal swipes first and hand off to parent paging at their edges (`coordinatesNestedHorizontalScrollViews`).

### Child `UIPageViewController` tabs

You can mix horizontal `.scroll` `UIPageViewController` tabs alongside normal single-page `SlidePagerPage` and static `UIViewController` tabs in `pages`. Conform the child pager (or its wrapper) to `SlidePagerNestedPaging` so edge availability is checked without querying `UIPageViewControllerDataSource` on gesture begin:

```swift
final class DeckPage: UIPageViewController, SlidePagerNestedPaging {
    var canNavigateBackward: Bool { currentIndex > 0 }
    var canNavigateForward: Bool { currentIndex < subpages.count - 1 }
    // ...
}
```

Scrollable sub-pages conforming to `SlidePagerPage` coordinate with the parent header automatically. Call `pager.refreshCurrentPageScrollView()` after programmatic sub-page swaps.

### Custom tab bar

Provide any `UIView` conforming to `SlidePagerTabBar`:

```swift
@MainActor
public protocol SlidePagerTabBar: AnyObject {
    var preferredHeight: CGFloat { get } // supports 0 to hide the bar
    var onSelection: ((Int) -> Void)? { get set }
    func reloadTabs(titles: [String])
    func setSelectedIndex(_ index: Int, animated: Bool)
    func setTransitionProgress(from: Int, to: Int, progress: CGFloat) // optional
}
```

<details>
<summary>Full UIKit API reference</summary>

| Property / Method | Behavior |
|---|---|
| `pages` | Replaces child pages and reloads tab titles. Preserves or clamps `selectedIndex`. |
| `reloadTabTitles()` | Reloads tab titles from `pages` without resetting displayed pages or scroll offsets. |
| `selectedIndex` / `selectPage(at:animated:)` | Switches the active page (pre-load assignments set the initial page). |
| `isPagingEnabled` | Toggles interactive horizontal swipe paging while keeping tab taps and programmatic selection active. |
| `coordinatesNestedHorizontalScrollViews` | Gives embedded carousels and child `UIPageViewController` tabs swipe priority before handing off at edges (`true` by default). |
| `refreshCurrentPageScrollView()` | Re-queries and aligns the active page's (or active child sub-page's) scroll view to the current header state. |
| `scrollsToTopOnActiveTabTap` / `scrollToTop(animated:)` | Scrolls the active page to top and expands the header. |
| `stickyState` / `setStickyState(_:animated:)` | Sets `.expanded`, `.collapsed`, or `.partiallyCollapsed(progress:)`. |
| `headerView` / `currentHeaderHeight` / `updateHeaderHeight(_:animated:)` | Swaps or resizes the header view (`nil` height uses Auto Layout fitting size). |
| `minimumHeaderHeight` | Pinned header height kept below the top safe area when collapsed (`0` by default). |
| `stretchesHeaderOnPullDown` | Stretches the header upward when pulling past `.expanded` (`false` by default). |
| `headerSnapBehavior` | `.none` (default) or `.nearest(threshold:)` to snap partially collapsed headers on release. |
| `tabBarView` | Replaces the tab bar and preserves the current selection. |
| `scrollView` | Read-only outer vertical `UIScrollView` (attach `UIRefreshControl` here for pull-to-refresh). |
| `delegate` | Sets the `SlidePagerDelegate` observer. |

</details>

## SwiftUI

On iOS 17+, use `SlidePager` with `@Observable` `SlidePagerModel` and `SlidePagerPageItem`:

```swift
import SwiftUI
import SlidePager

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
                    // Plain content; SlidePager provides each page's vertical ScrollView
                }
            }
            SlidePagerPageItem("Media") {
                MediaGridContent()
            }
        }
    }
}
```

- **Do not nest a vertical `ScrollView` or `List` inside `SlidePagerPageItem`.** Pass plain content (`LazyVStack`, `LazyVGrid`, `VStack`); `SlidePager` owns each page's vertical `ScrollView`.
- **Configuration:** Omit the `header:` closure for headerless mode, pass `onRefresh:` for pull-to-refresh, and use `SlidePagerPageItem(id:item:content:)` with `UnderlineTabBarView.TabItem` for icons, badges, and attributed titles.
- **State & control:** Observe and drive `SlidePagerModel` (`selectedID`, `selectedIndex`, `stickyState`, `headerOffset`, `pullDistance`, `pageProgress`, `isRefreshing`, `select(_:animated:)`, `scrollToTop(animated:)`, `setStickyState(_:animated:)`).
- **Platform notes:** iOS 18+ tracks scroll geometry directly; iOS 17 aligns inactive pages via `ScrollViewReader` (snapping partial headers on tab switches). `minimumHeaderHeight`, `headerSnapBehavior`, custom `SlidePagerTabBar` views, and `SlidePagerDelegate` are currently UIKit-only.

### iOS 15–16 (`SlidePagerView`)

For iOS 15–16 targets or mixing UIKit `UIViewController` pages via `SlidePagerTab(viewController:)`, use `SlidePagerView` and `SlidePagerTab` (a `UIViewControllerRepresentable` wrapper around `SlidePagerViewController`, deprecated on iOS 17+).

## Demo apps

- **[Example/UIKitDemo/SlidePagerDemoApp.xcodeproj](Example/UIKitDemo/SlidePagerDemoApp.xcodeproj)** (UIKit, iOS 15+): List (with a nested horizontal carousel), grid, short, and child `UIPageViewController` (`Deck`) tabs, plus a **Configure** menu exercising all `open` properties.
- **[Example/SwiftUIDemo/SlidePagerSwiftUIDemo.xcodeproj](Example/SwiftUIDemo/SlidePagerSwiftUIDemo.xcodeproj)** (SwiftUI, iOS 17+): Native `SlidePager` + `SlidePagerModel` demo with rich tab items, direct header dragging, and pull-to-refresh.

## License

MIT. See [LICENSE](LICENSE).
