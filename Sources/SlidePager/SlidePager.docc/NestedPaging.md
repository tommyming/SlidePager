# Nested horizontal scrolling and child pagers

Coordinate embedded horizontal carousels and child `UIPageViewController` tabs inside ``SlidePagerViewController``.

## Overview

When ``SlidePagerViewController/coordinatesNestedHorizontalScrollViews`` is `true` (the default), horizontal swipes go to the innermost scrollable horizontal container first. When that container reaches its leading or trailing edge, a swipe in the outward direction hands off to the parent ``SlidePagerViewController``.

This behavior supports:

- Embedded horizontal `UIScrollView` or `UICollectionView` carousels inside a page.
- Compositional layout orthogonal scrolling sections.
- Horizontal `.scroll` `UIPageViewController` tabs mixed alongside single-page ``SlidePagerPage`` and static `UIViewController` tabs.

## Host a child `UIPageViewController` tab

Add a horizontal `.scroll` `UIPageViewController` directly to ``SlidePagerViewController/pages`` or embed one inside a container view controller. Conform the child pager (or its wrapper) to ``SlidePagerNestedPaging`` so `SlidePager` checks edge availability without invoking `UIPageViewControllerDataSource` during gesture recognition.

```swift
import SlidePager
import UIKit

final class DeckPage: UIPageViewController,
    UIPageViewControllerDataSource,
    UIPageViewControllerDelegate,
    SlidePagerNestedPaging
{
    private let subpages: [UIViewController]
    private var currentIndex = 0

    var canNavigateBackward: Bool { currentIndex > 0 }
    var canNavigateForward: Bool { currentIndex < subpages.count - 1 }

    init(subpages: [UIViewController]) {
        self.subpages = subpages
        super.init(transitionStyle: .scroll, navigationOrientation: .horizontal)
        dataSource = self
        delegate = self
        if let first = subpages.first {
            setViewControllers([first], direction: .forward, animated: false)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func pageViewController(
        _ pageViewController: UIPageViewController,
        viewControllerBefore viewController: UIViewController
    ) -> UIViewController? {
        guard let index = subpages.firstIndex(of: viewController), index > 0 else { return nil }
        return subpages[index - 1]
    }

    func pageViewController(
        _ pageViewController: UIPageViewController,
        viewControllerAfter viewController: UIViewController
    ) -> UIViewController? {
        guard let index = subpages.firstIndex(of: viewController), index < subpages.count - 1 else { return nil }
        return subpages[index + 1]
    }

    func pageViewController(
        _ pageViewController: UIPageViewController,
        didFinishAnimating finished: Bool,
        previousViewControllers: [UIViewController],
        transitionCompleted completed: Bool
    ) {
        guard completed,
              let visible = viewControllers?.first,
              let index = subpages.firstIndex(of: visible)
        else { return }
        currentIndex = index
    }
}
```

## Keep vertical sticky scrolling in sync

Conform scrollable sub-pages inside the child `UIPageViewController` to ``SlidePagerPage``. As the user swipes between sub-pages, `SlidePagerViewController` detects the visible sub-page and aligns its scroll view to the current header state.

If you swap sub-pages programmatically with `setViewControllers(_:direction:animated:completion:)`, call ``SlidePagerViewController/refreshCurrentPageScrollView()`` so the new sub-page attaches and aligns immediately.
