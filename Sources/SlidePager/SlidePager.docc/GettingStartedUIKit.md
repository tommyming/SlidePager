# Getting started with UIKit

Host a collapsible header, a sticky tab bar, and `UIViewController` pages with ``SlidePagerViewController``.

## Create a pager

Provide an optional header view, a tab bar, and an array of child view controllers. The pager reads tab titles from each page's `title` property.

```swift
import SlidePager
import UIKit

let posts = PostsPage()
posts.title = "Posts"

let media = MediaPage()
media.title = "Media"

let pager = SlidePagerViewController(
    header: ProfileHeaderView(),
    headerHeight: 220,
    tabBar: UnderlineTabBarView(titles: []),
    pages: [posts, media]
)
pager.delegate = self
navigationController?.pushViewController(pager, animated: true)
```

Pass `nil` for `headerHeight` to compute the height from Auto Layout fitting size. Pass `nil` for `header` to start in headerless mode with the tab bar pinned immediately.

## Connect scrollable pages

Conform pages that contain a `UITableView`, `UICollectionView`, or `UIScrollView` to ``SlidePagerPage``. Return `nil` from ``SlidePagerPage/pageScrollView`` if the scroll view does not exist yet.

```swift
final class PostsPage: UIViewController, SlidePagerPage {
    let tableView = UITableView()
    var pageScrollView: UIScrollView? { tableView }
}
```

`SlidePagerViewController` leaves your scroll view's `delegate` and `contentInset` unchanged. Pages without scrollable content can omit ``SlidePagerPage`` and still collapse or expand the header on vertical drags.

## Configure header and tab bar behavior

Update header geometry and visual behavior at any time on ``SlidePagerViewController``:

- Call ``SlidePagerViewController/updateHeaderHeight(_:animated:)`` to resize the header while preserving collapse state.
- Set ``SlidePagerViewController/minimumHeaderHeight`` to keep a compact header strip pinned when collapsed.
- Set ``SlidePagerViewController/stretchesHeaderOnPullDown`` to stretch the header when pulling past the top edge.
- Set ``SlidePagerViewController/headerSnapBehavior`` to ``HeaderSnapBehavior/nearest(threshold:)`` to snap partially collapsed headers on release.
- Attach a `UIRefreshControl` to ``SlidePagerViewController/scrollView`` to enable pull-to-refresh.

Customize the built-in ``UnderlineTabBarView`` with ``UnderlineTabBarView/TabItem`` for icons, badges, and attributed titles, or pass any `UIView` conforming to ``SlidePagerTabBar``.

## Observe events

Assign ``SlidePagerViewController/delegate`` to receive optional ``SlidePagerDelegate`` callbacks for tab selection, page transitions, ``StickyState`` progress, and outer vertical scroll events.
