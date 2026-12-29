import UIKit

/// Manages KVO `contentOffset` observations, `StickyPanBypass` policies, and
/// pan-state targets for coordinated `SlidePagerPage` scroll views.
@MainActor
final class PageScrollObserverRegistry {
    struct CollapseDrag {
        weak var scrollView: UIScrollView?
        var pageStart: CGFloat
        var outerStart: CGFloat
    }

    private final class Observation {
        weak var scrollView: UIScrollView?
        let token: NSKeyValueObservation

        init(scrollView: UIScrollView, token: NSKeyValueObservation) {
            self.scrollView = scrollView
            self.token = token
        }
    }

    nonisolated(unsafe) private var observations: [Observation] = []
    var collapseDrag: CollapseDrag?

    var onOffsetChange: ((UIScrollView, CGPoint?) -> Void)?
    var onPanBegan: ((UIScrollView) -> Void)?

    deinit {
        let scrollViews = observations.compactMap(\.scrollView)
        guard !scrollViews.isEmpty else { return }
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                for scrollView in scrollViews {
                    StickyPanBypass.clearPolicy(on: scrollView)
                }
            }
        } else {
            DispatchQueue.main.async {
                for scrollView in scrollViews {
                    StickyPanBypass.clearPolicy(on: scrollView)
                }
            }
        }
    }

    /// Attaches KVO, pan-state tracking, and `StickyPanBypass` once per scroll view.
    func attach(
        to scrollView: UIScrollView,
        panPolicy: @escaping (UIPanGestureRecognizer) -> Bool
    ) {
        observations.removeAll { $0.scrollView == nil }
        guard !observations.contains(where: { $0.scrollView === scrollView }) else { return }
        let token = scrollView.observe(\.contentOffset, options: [.old, .new]) { [weak self] scrollView, change in
            // contentOffset KVO fires synchronously on the main thread while scrolling.
            MainActor.assumeIsolated {
                self?.onOffsetChange?(scrollView, change.oldValue)
            }
        }
        observations.append(Observation(scrollView: scrollView, token: token))
        // The first vertical drag is driven by the outer scroll view, which does
        // not delay touches. A later drag is this scroll view's own pan. Leaving
        // the delay on makes the content jump to the finger when the pan begins.
        scrollView.delaysContentTouches = false
        scrollView.panGestureRecognizer.addTarget(self, action: #selector(pagePanStateChanged(_:)))
        StickyPanBypass.setPolicy(on: scrollView, panPolicy)
        StickyPanBypass.install(for: scrollView.panGestureRecognizer)
    }

    /// Detaches all observations, pan policies, and gesture targets (including
    /// any loaded scroll views from `previousPages` that may not have been observed).
    func detachAll(previousPages: [UIViewController]) {
        var scrollViews: [UIScrollView] = observations.compactMap(\.scrollView)
        func collectScrollViews(from page: UIViewController) {
            guard page.isViewLoaded else { return }
            if let scrollView = (page as? SlidePagerPage)?.pageScrollView,
               !scrollViews.contains(where: { $0 === scrollView }) {
                scrollViews.append(scrollView)
            }
            if let childPVC = page as? UIPageViewController {
                for subpage in childPVC.viewControllers ?? [] {
                    collectScrollViews(from: subpage)
                }
            }
            for child in page.children {
                collectScrollViews(from: child)
            }
        }
        for page in previousPages {
            collectScrollViews(from: page)
        }
        for scrollView in scrollViews {
            StickyPanBypass.clearPolicy(on: scrollView)
            scrollView.panGestureRecognizer.removeTarget(self, action: #selector(pagePanStateChanged(_:)))
        }
        observations.removeAll()
        collapseDrag = nil
    }

    func forEachObservedScrollView(_ body: (UIScrollView) -> Void) {
        for entry in observations {
            if let scrollView = entry.scrollView {
                body(scrollView)
            }
        }
    }

    @objc private func pagePanStateChanged(_ pan: UIPanGestureRecognizer) {
        guard let scrollView = pan.view as? UIScrollView else { return }
        switch pan.state {
        case .began:
            if collapseDrag?.scrollView === scrollView {
                collapseDrag = nil
            }
            onPanBegan?(scrollView)
        case .ended, .cancelled, .failed:
            if collapseDrag?.scrollView === scrollView {
                collapseDrag = nil
            }
        default:
            break
        }
    }
}
