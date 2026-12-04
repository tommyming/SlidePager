import UIKit

/// Shared scroll-view offset and scrollability helpers used across coordinators.
@MainActor
enum ScrollViewMetrics {
    static func topRestingOffset(of scrollView: UIScrollView) -> CGFloat {
        -scrollView.adjustedContentInset.top
    }

    static func maxPageOffset(of page: UIScrollView) -> CGFloat {
        let top = topRestingOffset(of: page)
        return max(
            top,
            page.contentSize.height - page.bounds.height + page.adjustedContentInset.bottom
        )
    }

    static func pageCanScroll(_ page: UIScrollView) -> Bool {
        guard page.isScrollEnabled else { return false }
        return maxPageOffset(of: page) > topRestingOffset(of: page) + ScrollRules.epsilon
    }

    static func pin(_ scrollView: UIScrollView, toY y: CGFloat) {
        var offset = scrollView.contentOffset
        offset.y = y
        scrollView.setContentOffset(offset, animated: false)
    }

    static func pinToTopIfNeeded(_ scrollView: UIScrollView) {
        let top = topRestingOffset(of: scrollView)
        if abs(scrollView.contentOffset.y - top) > ScrollRules.epsilon {
            pin(scrollView, toY: top)
        }
    }
}
