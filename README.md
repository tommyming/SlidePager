# SlidePager

[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Ftommyming%2FSlidePager%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/tommyming/SlidePager)
[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Ftommyming%2FSlidePager%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/tommyming/SlidePager)

A sticky-header pager container for **UIKit (iOS 15+)** and **native SwiftUI (iOS 17+)** with three coordinated parts: a collapsible header, a sticky tab bar, and horizontally swipable pages.

```
┌──────────────────────────┐
│  Header (collapses)      │   scrolls fully out of view
│  Tab bar (sticky)        │   pins below the top safe-area inset
│  Page 1 | Page 2 | …     │   horizontal swipe paging
└──────────────────────────┘
```

While the header is visible, vertical drags collapse it. Once the tab bar reaches its sticky stop, vertical drags scroll the active page. Horizontal swipes stay dedicated to paging.

**Requirements:** iOS 15+ (UIKit & `SlidePagerView`) · iOS 17+ (native SwiftUI `SlidePager`) · Swift 6+ · Zero third-party dependencies

| Entry point | Framework & iOS | When to use |
|---|---|---|
| `SlidePagerViewController` | UIKit, iOS 15+ | Full-featured UIKit container hosting `UIViewController` pages (`SlidePagerPage`). |
| `SlidePager` + `SlidePagerModel` | Native SwiftUI, iOS 17+ | Pure SwiftUI paging and `@Observable` state with no `UIHostingController` bridging. |
| `SlidePagerView` | SwiftUI wrapper, iOS 15–16 | `UIViewControllerRepresentable` wrapper for iOS 15–16 or mixing UIKit `UIViewController` pages (deprecated on iOS 17+). |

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

## Quick start (UIKit)

```swift
import SlidePager

let posts = PostsPage()
posts.title = "Posts"
let replies = RepliesPage()
replies.title = "Replies"
let media = MediaPage()
media.title = "Media"

let pager = SlidePagerViewController(
    header: ProfileHeaderView(), // any UIView (or nil)
    headerHeight: 220,           // explicit height, or nil for Auto Layout fitting size
    tabBar: UnderlineTabBarView(titles: []),
    pages: [posts, replies, media]
)
pager.delegate = self

navigationController?.pushViewController(pager, animated: true)
```

Pages with scrollable content (`UITableView`, `UICollectionView`, or `UIScrollView`) conform to `SlidePagerPage`:

```swift
final class PostsPage: UIViewController, SlidePagerPage {
    let tableView = UITableView()
    var pageScrollView: UIScrollView? { tableView }
}
```

- **Non-invasive:** SlidePager never replaces a page scroll view's `delegate` or content insets. It observes `contentOffset` and coordinates pan ownership (disabling `delaysContentTouches` and briefly suspending page `bounces` during cross-boundary handoffs).
- **Static & lazy pages:** Pages without scrollable content can omit `SlidePagerPage`—vertical drags anywhere on them still collapse and expand the header. Pages that create their scroll view asynchronously can return `nil` until it exists.
- **Child `UIPageViewController` tabs:** Mix horizontal `.scroll` `UIPageViewController` tabs alongside single-page `SlidePagerPage` and static `UIViewController` tabs in `pages`. Horizontal swipes go to the child `UIPageViewController` first and hand off to the parent pager at its first and last sub-pages. Conform the child pager (or its wrapper controller) to `SlidePagerNestedPaging` to report edge availability without querying `UIPageViewControllerDataSource` on gesture begin. Scrollable sub-pages conforming to `SlidePagerPage` coordinate with the parent header automatically, and `refreshCurrentPageScrollView()` resyncs immediately after programmatic sub-page swaps:

```swift
final class DeckPage: UIPageViewController, SlidePagerNestedPaging {
    var canNavigateBackward: Bool { currentIndex > 0 }
    var canNavigateForward: Bool { currentIndex < subpages.count - 1 }
    // ...
}
```
- **Tab titles:** Populated automatically from each page's `title` (falling back to `"Tab 1"`, `"Tab 2"`, … for `nil` titles) whenever the pager loads or `pages` / `tabBarView` changes.

## Headers

- **Fixed height:** Pass `headerHeight: 220` or assign `pager.currentHeaderHeight = 220`.
- **Auto Layout height:** Pass `headerHeight: nil` (or call `updateHeaderHeight(nil, animated: false)`) to derive height from the header's fitting size.
- **Dynamic updates:** Call `pager.updateHeaderHeight(320, animated: true)` at any time. A fully collapsed header stays collapsed; otherwise the current collapse offset is preserved and clamped to the new range.
- **Minimum pinned height:** Set `pager.minimumHeaderHeight = 60` to keep a compact header strip pinned below the top safe area when collapsed (defaults to `0`).
- **Stretchy header:** Set `pager.stretchesHeaderOnPullDown = true` to stretch the header upward into the overscroll gap when pulling past `.expanded`.
- **Collapse snapping:** Set `pager.headerSnapBehavior = .nearest()` (or `.nearest(threshold: 0.4)`) to snap partially collapsed headers on release (defaults to `.none`).
- **Headerless mode:** Omit the header with `SlidePagerViewController(tabBar:pages:)` or assign `pager.headerView = nil`. The tab bar pins immediately and scrollable pages retain native bouncing and `UIRefreshControl`.
- **Pull-to-refresh:** Attach a `UIRefreshControl` directly to `pager.scrollView.refreshControl` to support pull-to-refresh across both headered and headerless pagers:

```swift
let refresh = UIRefreshControl()
refresh.addTarget(self, action: #selector(didPullToRefresh), for: .valueChanged)
pager.scrollView.refreshControl = refresh
```

## Tab bars

The built-in `UnderlineTabBarView` is `open` and supports live configuration of `underlineColor`, `underlineHeight`, `underlineWidth` (`.automatic`, `.fixed(_:)`, `.content(padding:)`, `.tab(inset:)`), `titleFont`, `tabTitleColor`, `selectedTabTitleColor`, `badgeBackgroundColor`, `badgeTextColor`, `badgeFont`, `distribution` (`.leading` scrollable tabs by default, or `.fillEqually`), `contentInsets`, `tabSpacing`, `separatorColor`, and `adjustsFontForContentSizeCategory` (Dynamic Type). Use `UnderlineTabBarView.TabItem` (`UnderlineTabBarView(items:)`, `reloadTabs(items:)`, `setItem(_:at:)`, `setBadge(_:at:)`) for icons, badges, or attributed titles. Passing a preconfigured `UnderlineTabBarView(items:)` into `SlidePagerViewController` keeps its icons, badges, and attributed titles intact on load and across `reloadTabTitles()`. `preferredHeight` defaults to `46` and grows automatically for large Dynamic Type text when `adjustsFontForContentSizeCategory` is `true`. Subclasses can override `preferredHeight` and `SlidePagerTabBar` methods. `StickyState`, `HeaderSnapBehavior`, `UnderlineTabBarView.Distribution`, and `UnderlineTabBarView.UnderlineWidth` conform to `Sendable`.

To use a custom tab bar, provide any `UIView` conforming to `SlidePagerTabBar`:

```swift
@MainActor
public protocol SlidePagerTabBar: AnyObject {
    var preferredHeight: CGFloat { get } // supports 0 to hide the bar
    var onSelection: ((Int) -> Void)? { get set }
    func reloadTabs(titles: [String])
    func setSelectedIndex(_ index: Int, animated: Bool)
    func setTransitionProgress(from: Int, to: Int, progress: CGFloat) // optional (default no-op)
}
```

- Invoke `onSelection` when the user taps a tab.
- `setSelectedIndex(_:animated:)` is called when a swipe, tab tap, or programmatic selection settles.
- `setTransitionProgress(from:to:progress:)` updates continuously from `0` (`from`) to `1` (`to`) during interactive swipes.

## Configuring & subclassing

`SlidePagerViewController` and its configuration properties are `open`. You can instantiate it directly, assign properties at any time, or subclass it using the zero-argument `init()` and configure it in `viewDidLoad()`:

```swift
final class ProfileViewController: SlidePagerViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        headerView = ProfileHeaderView()
        currentHeaderHeight = 220
        pages = [PostsPage(), RepliesPage(), MediaPage()]
    }
}
```

| Property / Method | Behavior |
|---|---|
| `pages` | Replaces child pages (including `[]` to clear) and reloads tab titles. Preserves or clamps `selectedIndex`. |
| `reloadTabTitles()` | Reloads tab bar titles from `pages` without resetting displayed pages or scroll offsets. |
| `selectedIndex` | Switches pages without animation (out-of-range values ignored). Pre-load assignments set the initial page and tab. |
| `selectPage(at:animated:)` | Programmatically switches pages, optionally animating. |
| `isPagingEnabled` | Enables/disables interactive horizontal swipe paging while keeping tab taps and programmatic selection working. |
| `coordinatesNestedHorizontalScrollViews` | Coordinates embedded horizontal scroll views (carousels, orthogonal collection sections, and horizontal `.scroll` child `UIPageViewController` tabs) so they consume swipes first and hand off to parent paging at their edges (`true` by default). |
| `refreshCurrentPageScrollView()` | Re-queries and aligns the active page's (or active child `UIPageViewController` sub-page's) scroll view to the current header state after programmatic inner swaps. |
| `scrollsToTopOnActiveTabTap` | When `true` (default), tapping the already-selected tab scrolls the active page to top and expands the header. |
| `scrollToTop(animated:)` | Scrolls the active page to its top resting offset and expands the header. |
| `stickyState` | Scrolls to `.expanded`, `.collapsed`, or `.partiallyCollapsed(progress:)`. Pre-load assignments apply on first layout. |
| `setStickyState(_:animated:)` | Scrolls to `.expanded`, `.collapsed`, or `.partiallyCollapsed(progress:)`, optionally animating (respects Reduce Motion). |
| `headerView` | Swaps the header view above the tab bar, or removes it when set to `nil`. |
| `currentHeaderHeight` | Updates explicit header height without animation (see also `updateHeaderHeight(_:animated:)`). |
| `minimumHeaderHeight` | Height of the header that stays pinned below the top safe area when collapsed (`0` by default). |
| `stretchesHeaderOnPullDown` | Stretches the header view upward when pulling past `.expanded` (`false` by default). |
| `headerSnapBehavior` | `.none` (default) or `.nearest(threshold:)` to snap partially collapsed headers after drag/coast ends. |
| `tabBarView` | Replaces the tab bar, reloads titles from `pages`, and preserves the current selection. |
| `scrollView` | Read-only outer vertical `UIScrollView` (e.g. attach a `UIRefreshControl` for pull-to-refresh). |
| `delegate` | Sets the `SlidePagerDelegate` observer. |

## Observing state (UIKit)

All `SlidePagerDelegate` methods are optional (default no-op implementations) and delivered on `@MainActor`:

```swift
func slidePager(_ pager: SlidePagerViewController, didSelectTabAt index: Int)
func slidePager(_ pager: SlidePagerViewController, didReselectTabAt index: Int)
func slidePager(_ pager: SlidePagerViewController, didTransitionToPageAt index: Int)
func slidePager(_ pager: SlidePagerViewController, didChangeStickyState state: StickyState)

// Outer vertical scroll view only (page scroll views keep their own delegates)
func slidePager(_ pager: SlidePagerViewController, scrollViewDidScroll scrollView: UIScrollView)
func slidePager(_ pager: SlidePagerViewController, scrollViewWillBeginDragging scrollView: UIScrollView)
func slidePager(_ pager: SlidePagerViewController, scrollViewDidEndDragging scrollView: UIScrollView, willDecelerate decelerate: Bool)
func slidePager(_ pager: SlidePagerViewController, scrollViewDidEndDecelerating scrollView: UIScrollView)
```

`didChangeStickyState` fires continuously during collapse/expand with `.expanded`, `.partiallyCollapsed(progress:)` (`0…1`, convenient for parallax effects), or `.collapsed`.

## SwiftUI

On iOS 17+, use `SlidePager` with `@Observable` `SlidePagerModel` and `SlidePagerPageItem`. `SlidePager` uses native SwiftUI `ScrollView` paging and Observation rather than UIKit hosting:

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
                    // Plain content; SlidePager wraps each page in a vertical ScrollView
                }
            }
            SlidePagerPageItem("Media") {
                MediaGridContent()
            }
        }
    }
}
```

- **Do not nest a vertical `ScrollView` or `List` inside `SlidePagerPageItem`.** `SlidePager` provides each page's vertical `ScrollView`, so pass plain content such as `LazyVStack`, `LazyVGrid`, or `VStack`. `SlidePagerPageItem(_:id:content:)` defaults `id` to `AnyHashable(title)`. Use `SlidePagerPageItem(id:item:content:)` with `UnderlineTabBarView.TabItem` for tab icons, badges, and attributed titles. `SlidePagerPageBuilder` also supports `if #available(...)` blocks inside `pages:`.
- **Header, gestures, and pull-to-refresh.** Omit the `header:` closure (`SlidePager(model:tabBarHeight:isPagingEnabled:onRefresh:pages:)`) for headerless mode. Set `tabBarHeight` (`46` by default), toggle `isPagingEnabled` (`true` by default) or `stretchesHeaderOnPullDown` (`true` by default), and pass a `@MainActor` async `onRefresh` closure for pull-to-refresh. Vertical drags started directly on the header collapse and expand it while keeping buttons inside the header tappable.
- **Model state and control.** `SlidePagerModel` exposes observable `selectedID`, `selectedIndex`, `stickyState`, `headerOffset`, `pullDistance`, `pageProgress`, and `isRefreshing`, plus `select(_:animated:)`, `scrollToTop(animated:)`, and `setStickyState(_:animated:)`. Once pages are configured, `select(_:animated:)` ignores unknown IDs, and switching to a lazily mounted or remounted page preserves the active header collapse offset.
- **iOS 17 vs. iOS 18+ alignment.** On iOS 18+, `SlidePager` uses `onScrollGeometryChange` and `ScrollPosition` for exact offset tracking and alignment with no `GeometryReader` preference overhead. On iOS 17, inactive pages align through `ScrollViewReader`, snapping partially collapsed headers to expanded or collapsed on tab switches.
- **Differences from UIKit.** `minimumHeaderHeight`, `headerSnapBehavior`, custom `SlidePagerTabBar` views, and `SlidePagerDelegate` are currently UIKit-only (`SlidePagerViewController`). In native SwiftUI, observe `SlidePagerModel` directly instead of using a delegate.

### iOS 15–16 (`SlidePagerView`)

For iOS 15–16 targets—or when mixing UIKit `UIViewController` pages via `SlidePagerTab(viewController:)`—use `SlidePagerView` and `SlidePagerTab`. `SlidePagerView` wraps `SlidePagerViewController` in a `UIViewControllerRepresentable` and discovers the primary `UIScrollView` inside hosted SwiftUI `ScrollView` and `List` pages. On iOS 17+, `SlidePagerView`, `SlidePagerTab`, and `SlidePagerHostingPageController` are deprecated in favor of `SlidePager` and `SlidePagerModel`.

## Behavior & trade-offs

- **Gesture ownership:** Vertical drags scroll the outer container while the header is visible, hand off seamlessly to the current page once pinned, and expand the header again when pulling down from the top of the page. Short or non-scrolling pages still collapse/expand the header and bounce vertically. Embedded horizontal scroll views (carousels, compositional orthogonal sections, and horizontal `.scroll` child `UIPageViewController` tabs) consume swipes first and hand off to parent paging at their leading/trailing edges.
- **No snapping by default:** A partially collapsed header rests wherever you release it (`.none`). On `SlidePagerViewController`, opt in with `headerSnapBehavior = .nearest(threshold:)`.
- **Independent header & paging:** Horizontal swipes never move the header; incoming pages stay synced to the current collapse state while preserving individual scroll offsets when collapsed.
- **Adaptive layout & platform support:** Derives all geometry from container bounds, trait collections, and safe-area insets (supporting rotation, Split View, Stage Manager, and dynamic nav bars), supports RTL layouts, and coordinates status-bar scroll-to-top (`scrollsToTop`) automatically.
- **Trade-offs:** Flick coasting continues across the header/page boundary in both directions; horizontal page swipes start below the tab bar; and child pages stay mounted in memory to preserve their scroll positions.

## Demo & tests

- **`Example/UIKitDemo/SlidePagerDemoApp.xcodeproj`** (UIKit, iOS 15+): Open in Xcode and press **Cmd+R** to explore list (with a nested horizontal carousel), grid, short, and nested child `UIPageViewController` (`Deck`) tabs alongside a **Configure** menu exercising all `open` properties and rich `UnderlineTabBarView(items:)` tab items.
- **`Example/SwiftUIDemo/SlidePagerSwiftUIDemo.xcodeproj`** (native SwiftUI, iOS 17+): Open in Xcode and press **Cmd+R** to run the native `SlidePager` + `SlidePagerModel` demo app (including rich tab items, direct header dragging, and pull-to-refresh) and its UI tests.

From the command line (pick an available simulator from `xcrun simctl list devices available`):

```sh
# Build the UIKit demo app (iOS 15+)
xcodebuild -project Example/UIKitDemo/SlidePagerDemoApp.xcodeproj \
    -scheme SlidePagerDemoApp \
    -destination 'platform=iOS Simulator,name=iPhone 17' \
    build

# Run the native SwiftUI demo UI tests (iOS 17+)
xcodebuild test \
    -project Example/SwiftUIDemo/SlidePagerSwiftUIDemo.xcodeproj \
    -scheme SlidePagerSwiftUIDemo \
    -destination 'platform=iOS Simulator,name=iPhone 17' \
    -parallel-testing-enabled NO

# Run the package test suite (UIKit requires an iOS Simulator destination)
xcodebuild test \
    -scheme SlidePager \
    -destination 'platform=iOS Simulator,name=iPhone 17'
```

## License

MIT. See [LICENSE](LICENSE).
