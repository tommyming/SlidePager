#if canImport(SwiftUI)
import SwiftUI
import Testing
import UIKit
@testable import SlidePager

@MainActor
@Suite(.tags(.uiKitHeadless))
struct SlidePagerViewSwiftUITests {

    @Test("SlidePagerHostingPageController discovers the primary vertical UIScrollView inside a SwiftUI ScrollView")
    func hostingPageDiscoversSwiftUIScrollView() {
        let controller = SlidePagerHostingPageController(
            title: "Feed",
            rootView: ScrollView {
                VStack(spacing: 12) {
                    ForEach(0..<40, id: \.self) { index in
                        Text("Row \(index)")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
            }
        )

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.frame = window.bounds
        controller.view.setNeedsLayout()
        controller.view.layoutIfNeeded()

        #expect(controller.title == "Feed")
        #expect(controller.pageScrollView != nil)
    }

    @Test("SlidePagerHostingPageController returns nil pageScrollView for non-scrolling SwiftUI views")
    func hostingPageReturnsNilForStaticView() {
        let controller = SlidePagerHostingPageController(
            title: "About",
            rootView: Text("Static page")
        )
        controller.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        controller.view.layoutIfNeeded()

        #expect(controller.pageScrollView == nil)
    }

    @Test("SlidePagerView Coordinator configures header, tabs, options, refresh control, and caches pages across updates")
    func coordinatorAppliesConfigurationAndPreservesPageInstances() {
        var selected = 0
        var sticky: StickyState = .expanded
        var reselected: [Int] = []

        let selectedBinding = Binding(get: { selected }, set: { selected = $0 })
        let stickyBinding = Binding(get: { sticky }, set: { sticky = $0 })

        let firstView = SlidePagerView(
            headerHeight: 200,
            tabs: [
                SlidePagerTab(id: "posts", item: UnderlineTabBarView.TabItem(title: "Posts", badge: "2")) {
                    Text("Posts")
                },
                SlidePagerTab(id: "media", item: UnderlineTabBarView.TabItem(title: "Media")) {
                    Text("Media")
                },
            ],
            selectedIndex: selectedBinding,
            stickyState: stickyBinding,
            isPagingEnabled: false,
            scrollsToTopOnActiveTabTap: false,
            coordinatesNestedHorizontalScrollViews: false,
            minimumHeaderHeight: 48,
            stretchesHeaderOnPullDown: true,
            headerSnapBehavior: .nearest(threshold: 0.4),
            onReselectTab: { reselected.append($0) },
            onRefresh: { }
        ) {
            Color.blue
        }

        let coordinator = firstView.makeCoordinator()
        let pager = SlidePagerViewController()
        pager.delegate = coordinator
        coordinator.apply(parent: firstView, to: pager, isInitial: true)

        pager.loadViewIfNeeded()
        pager.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        pager.view.layoutIfNeeded()

        #expect(pager.headerView != nil)
        #expect(abs(pager.currentHeaderHeight - 200) < 0.5)
        #expect(pager.pages.count == 2)
        #expect(!pager.isPagingEnabled)
        #expect(!pager.scrollsToTopOnActiveTabTap)
        #expect(!pager.coordinatesNestedHorizontalScrollViews)
        #expect(abs(pager.minimumHeaderHeight - 48) < 0.5)
        #expect(pager.stretchesHeaderOnPullDown)
        #expect(pager.headerSnapBehavior == .nearest(threshold: 0.4))
        #expect(pager.scrollView.refreshControl != nil)

        let originalFirstPage = pager.pages[0]
        let originalSecondPage = pager.pages[1]

        // Re-apply with updated badge, selection, and removed refresh handler:
        // page instances should be preserved in place rather than recreated.
        selected = 1
        let updatedView = SlidePagerView(
            headerHeight: 180,
            tabs: [
                SlidePagerTab(id: "posts", item: UnderlineTabBarView.TabItem(title: "Posts", badge: "5")) {
                    Text("Posts updated")
                },
                SlidePagerTab(id: "media", item: UnderlineTabBarView.TabItem(title: "Media")) {
                    Text("Media")
                },
            ],
            selectedIndex: selectedBinding,
            stickyState: stickyBinding,
            isPagingEnabled: true,
            onReselectTab: { reselected.append($0) }
        ) {
            Color.teal
        }
        coordinator.apply(parent: updatedView, to: pager, isInitial: false)

        #expect(pager.pages[0] === originalFirstPage)
        #expect(pager.pages[1] === originalSecondPage)
        #expect(pager.isPagingEnabled)
        #expect(pager.scrollView.refreshControl == nil)
        #expect(abs(pager.currentHeaderHeight - 180) < 0.5)

        let bar = pager.tabBarView as? UnderlineTabBarView
        #expect(bar?.buttons.first?.accessibilityLabel == "Posts, 5")

        // Reselecting active tab forwards to SwiftUI callback.
        coordinator.slidePager(pager, didReselectTabAt: 0)
        #expect(reselected == [0])
    }

    @Test("Headerless SlidePagerView installs no headerView and supports mixed UIKit pages")
    func headerlessSwiftUIWrapperWithUIKitPage() {
        let uikitPage = UIViewController()
        uikitPage.title = "Legacy"

        let view = SlidePagerView(
            tabs: [
                SlidePagerTab("SwiftUI") { Text("Hello") },
                SlidePagerTab(viewController: uikitPage),
            ]
        )

        let coordinator = view.makeCoordinator()
        let pager = SlidePagerViewController()
        pager.delegate = coordinator
        coordinator.apply(parent: view, to: pager, isInitial: true)
        pager.loadViewIfNeeded()

        #expect(pager.headerView == nil)
        #expect(pager.pages.count == 2)
        #expect(pager.pages[1] === uikitPage)
    }

    @Test("SlidePagerView Coordinator ignores stale stickyState echoes during continuous drags")
    func coordinatorDoesNotFightInteractiveStickyStateDrag() {
        var sticky: StickyState = .expanded
        let stickyBinding = Binding(get: { sticky }, set: { sticky = $0 })

        let view = SlidePagerView(
            headerHeight: 200,
            tabs: [
                SlidePagerTab("Posts") { Text("Posts") },
                SlidePagerTab("Media") { Text("Media") },
            ],
            stickyState: stickyBinding
        ) {
            Color.blue
        }

        let coordinator = view.makeCoordinator()
        let pager = SlidePagerViewController()
        pager.delegate = coordinator
        coordinator.apply(parent: view, to: pager, isInitial: true)
        pager.loadViewIfNeeded()
        pager.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        pager.view.layoutIfNeeded()

        // Simulate interactive drag moving header to 0.25, then 0.50 before SwiftUI applies the update.
        pager.outerScrollView.setContentOffset(CGPoint(x: 0, y: 50), animated: false)
        #expect(pager.stickyState == .partiallyCollapsed(progress: 0.25))
        pager.outerScrollView.setContentOffset(CGPoint(x: 0, y: 100), animated: false)
        #expect(pager.stickyState == .partiallyCollapsed(progress: 0.5))

        // Re-applying with unchanged SwiftUI binding (.expanded) must NOT snap the pager back to 0.
        coordinator.apply(parent: view, to: pager, isInitial: false)
        #expect(abs(pager.outerScrollView.contentOffset.y - 100) < 0.6)
        #expect(pager.stickyState == .partiallyCollapsed(progress: 0.5))

        // An explicit SwiftUI binding change (.collapsed) still applies normally.
        sticky = .collapsed
        coordinator.apply(parent: view, to: pager, isInitial: false)
        #expect(abs(pager.outerScrollView.contentOffset.y - 200) < 0.6)
        #expect(pager.stickyState == .collapsed)
    }
}
#endif
