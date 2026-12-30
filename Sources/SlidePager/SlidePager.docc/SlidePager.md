# ``SlidePager``

A sticky-header pager container for UIKit and native SwiftUI.

## Overview

`SlidePager` coordinates a collapsible header, a sticky tab bar, and horizontally swipable pages. Vertical drags collapse the header first. Once the tab bar pins below the top safe-area inset, vertical drags scroll the active page. Horizontal swipes stay dedicated to paging.

Choose the entry point that matches your app framework and minimum deployment target:

- Use ``SlidePagerViewController`` for UIKit apps on iOS 15 and later.
- Use ``SlidePager`` and ``SlidePagerModel`` for native SwiftUI apps on iOS 17 and later.
- Use ``SlidePagerView`` and ``SlidePagerTab`` for SwiftUI apps targeting iOS 15 or iOS 16, or when mixing UIKit pages into SwiftUI.

## Topics

### Essentials

- <doc:GettingStartedUIKit>
- <doc:GettingStartedSwiftUI>
- <doc:NestedPaging>

### UIKit container

- ``SlidePagerViewController``
- ``SlidePagerPage``
- ``SlidePagerNestedPaging``
- ``SlidePagerDelegate``
- ``SlidePagerTabBar``
- ``SlidePagerTabBarView``
- ``UnderlineTabBarView``

### Native SwiftUI (iOS 17+)

- ``SlidePager``
- ``SlidePagerModel``
- ``SlidePagerPageItem``
- ``SlidePagerPageBuilder``
- ``ScrollCommand``

### State and header behavior

- ``StickyState``
- ``HeaderSnapBehavior``

### SwiftUI wrapper (iOS 15 and 16)

- ``SlidePagerView``
- ``SlidePagerTab``
- ``SlidePagerHostingPageController``
