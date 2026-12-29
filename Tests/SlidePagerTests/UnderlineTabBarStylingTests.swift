import UIKit
import Testing
@testable import SlidePager

/// Proves styling properties and `SlidePagerTabBar` methods are `open` and overridable outside the module.
private final class TallUnderlineTabBar: UnderlineTabBarView {
    override var preferredHeight: CGFloat { 64 }
    var customSetSelectedCount = 0

    override func setSelectedIndex(_ index: Int, animated: Bool) {
        customSetSelectedCount += 1
        super.setSelectedIndex(index, animated: animated)
    }
}

/// `UnderlineTabBarView` behavior not covered by `UnderlineTabBarViewTests`:
/// styling propagation, invalid indices, progress clamping, and empty reloads.
@MainActor
@Suite(.tags(.uiKitHeadless))
struct UnderlineTabBarStylingTests {

    private func makeLaidOutBar(titles: [String] = ["One", "Two", "Three"]) -> UnderlineTabBarView {
        let bar = UnderlineTabBarView(titles: titles)
        bar.frame = CGRect(x: 0, y: 0, width: 320, height: bar.preferredHeight)
        bar.layoutIfNeeded()
        return bar
    }

    /// Finds the 3pt underline indicator by shape, mirroring the existing tests.
    private func underlineView(in bar: UnderlineTabBarView) -> UIView? {
        func find(in view: UIView) -> UIView? {
            if abs(view.bounds.height - 3) < 0.5, view.bounds.width > 0, !(view is UIScrollView) {
                return view
            }
            for subview in view.subviews {
                if let found = find(in: subview) { return found }
            }
            return nil
        }
        return find(in: bar)
    }

    // MARK: - Styling

    @Test("a subclass can override the open preferred height")
    func subclassOverridesPreferredHeight() {
        let bar = TallUnderlineTabBar(titles: ["One"])
        #expect(bar.preferredHeight == 64)
        bar.underlineColor = .systemPink
        #expect(bar.underlineColor == .systemPink)
    }

    @Test("style properties propagate to every tab")
    func stylingPropagates() {
        let bar = makeLaidOutBar()
        let font = UIFont.monospacedSystemFont(ofSize: 20, weight: .bold)
        let unselected = UIColor.systemRed
        let selected = UIColor.systemGreen

        bar.titleFont = font
        bar.tabTitleColor = unselected
        bar.selectedTabTitleColor = selected

        for button in bar.buttons {
            #expect(button.titleFont == font)
            #expect(button.textColor == unselected)
            #expect(button.selectedTextColor == selected)
        }
    }

    @Test("underline color retints the indicator")
    func underlineColorRetints() {
        let bar = makeLaidOutBar()
        bar.underlineColor = .systemOrange
        #expect(underlineView(in: bar)?.backgroundColor == .systemOrange)
    }

    // MARK: - Invalid indices

    @Test("out-of-range selection is ignored", arguments: [-1, 3, 99])
    func invalidSelectionIgnored(index: Int) {
        let bar = makeLaidOutBar()
        bar.setSelectedIndex(1, animated: false)
        bar.setSelectedIndex(index, animated: false)

        #expect(bar.selectedIndex == 1)
        #expect(bar.buttons[1].isSelected)
        #expect(!bar.buttons[0].isSelected)
    }

    @Test("out-of-range transition progress is ignored", arguments: [-1, 3])
    func invalidTransitionIgnored(badIndex: Int) {
        let bar = makeLaidOutBar()
        let before = underlineView(in: bar)?.frame

        bar.setTransitionProgress(from: badIndex, to: 0, progress: 0.5)
        bar.setTransitionProgress(from: 0, to: badIndex, progress: 0.5)

        #expect(underlineView(in: bar)?.frame == before)
    }

    // MARK: - Progress clamping

    @Test("transition progress clamps to 0…1")
    func transitionProgressClamps() {
        let bar = makeLaidOutBar(titles: ["One", "Two"])

        bar.setTransitionProgress(from: 0, to: 1, progress: 1)
        let full = underlineView(in: bar)?.frame
        bar.setSelectedIndex(0, animated: false)
        let start = underlineView(in: bar)?.frame
        #expect(full != start)

        bar.setTransitionProgress(from: 0, to: 1, progress: 2.5)
        #expect(underlineView(in: bar)?.frame == full)

        bar.setTransitionProgress(from: 0, to: 1, progress: -3)
        #expect(underlineView(in: bar)?.frame == start)
    }

    // MARK: - Reloads

    @Test("reloading with no titles clears the bar and resets selection")
    func emptyReload() {
        let bar = makeLaidOutBar()
        bar.setSelectedIndex(2, animated: false)

        bar.reloadTabs(titles: [])
        #expect(bar.buttons.isEmpty)
        #expect(bar.selectedIndex == 0)

        bar.reloadTabs(titles: ["Solo"])
        #expect(bar.buttons.count == 1)
        #expect(bar.selectedIndex == 0)
        #expect(bar.buttons[0].isSelected)
    }

    // MARK: - Distribution

    @Test("distribution toggles the tab scroller")
    func distributionTogglesScrolling() {
        let bar = makeLaidOutBar()
        let scroller = bar.subviews.compactMap { $0 as? UIScrollView }.first
        #expect(scroller?.isScrollEnabled == true)
        #expect(scroller?.scrollsToTop == false)

        bar.distribution = .fillEqually
        bar.layoutIfNeeded()
        #expect(scroller?.isScrollEnabled == false)

        bar.distribution = .leading
        bar.layoutIfNeeded()
        #expect(scroller?.isScrollEnabled == true)
    }

    @Test("in RTL layout the first tab sits to the right of the second tab")
    func rtlTabOrdering() throws {
        let bar = UnderlineTabBarView(titles: ["One", "Two", "Three"])
        bar.semanticContentAttribute = .forceRightToLeft
        bar.frame = CGRect(x: 0, y: 0, width: 320, height: bar.preferredHeight)
        bar.layoutIfNeeded()

        let firstMidX = try #require(underlineView(in: bar)).frame.midX
        bar.setSelectedIndex(1, animated: false)
        let secondMidX = try #require(underlineView(in: bar)).frame.midX

        #expect(firstMidX > secondMidX)
    }

    // MARK: - Accessibility & sizing

    @Test("selection flips accessibility traits and labels stay set")
    func accessibilityTraits() {
        let bar = makeLaidOutBar()
        bar.setSelectedIndex(1, animated: false)

        #expect(bar.buttons[1].accessibilityTraits.contains(.selected))
        #expect(!bar.buttons[0].accessibilityTraits.contains(.selected))
        #expect(bar.buttons[0].accessibilityTraits.contains(.button))
        #expect(bar.buttons[0].accessibilityLabel == "One")
    }

    @Test("a tab sizes to its title plus padding")
    func tabIntrinsicSize() {
        let button = TabButton(title: "Profile", index: 0)
        let label = UILabel()
        label.text = "Profile"
        label.font = .systemFont(ofSize: 15, weight: .semibold)
        let labelSize = label.intrinsicContentSize

        #expect(abs(button.intrinsicContentSize.width - (labelSize.width + 32)) < 0.5)
        #expect(abs(button.intrinsicContentSize.height - (labelSize.height + 22)) < 0.5)
    }

    @Test("changing titleFont invalidates tab width and repositions the underline")
    func titleFontChangeRepositionsUnderline() throws {
        let bar = makeLaidOutBar(titles: ["Home", "Explore", "Notifications"])
        bar.setSelectedIndex(1, animated: false)
        let beforeMidX = try #require(underlineView(in: bar)).frame.midX

        bar.titleFont = .systemFont(ofSize: 26, weight: .bold)
        bar.layoutIfNeeded()

        let buttonMidX = bar.buttons[1].convert(CGPoint(x: bar.buttons[1].bounds.midX, y: 0), to: bar).x
        let afterMidX = try #require(underlineView(in: bar)).frame.midX
        #expect(afterMidX > beforeMidX)
        #expect(abs(afterMidX - buttonMidX) < 1)
    }

    @Test("pre-layout fillEqually computes equal slot position before buttons lay out")
    func preLayoutFillEquallyUnderlinePosition() throws {
        let bar = UnderlineTabBarView(titles: ["A", "B", "C"], distribution: .fillEqually)
        bar.frame = CGRect(x: 0, y: 0, width: 320, height: bar.preferredHeight)
        // Intentionally call setSelectedIndex before the first layout pass.
        bar.setSelectedIndex(1, animated: false)

        let underline = try #require(underlineView(in: bar))
        #expect(abs(underline.frame.midX - 160) < 1)
    }

    @Test("pre-selected off-screen tab scrolls into view on first layout")
    func preSelectedOffScreenTabScrollsIntoView() throws {
        let titles = (1...12).map { "Category \($0)" }
        let bar = UnderlineTabBarView(titles: titles)
        bar.setSelectedIndex(10, animated: false)

        bar.frame = CGRect(x: 0, y: 0, width: 320, height: bar.preferredHeight)
        bar.layoutIfNeeded()

        let scroller = try #require(bar.subviews.compactMap { $0 as? UIScrollView }.first)
        #expect(scroller.contentOffset.x > 0)
    }

    @Test("reloading empty titles clears transition tracking state")
    func emptyReloadClearsTransitionTracking() throws {
        let bar = makeLaidOutBar(titles: ["One", "Two"])
        bar.setTransitionProgress(from: 0, to: 1, progress: 0.4)

        bar.reloadTabs(titles: [])
        bar.reloadTabs(titles: ["Alpha", "Beta"])
        bar.layoutIfNeeded()

        let firstMidX = bar.buttons[0].convert(CGPoint(x: bar.buttons[0].bounds.midX, y: 0), to: bar).x
        let underline = try #require(underlineView(in: bar))
        #expect(abs(underline.frame.midX - firstMidX) < 1)
    }

    @Test("underlineHeight, contentInsets, tabSpacing, separatorColor, and Dynamic Type configure cleanly")
    func extendedStylingAndHighlightFeedback() throws {
        let bar = TallUnderlineTabBar(titles: ["One", "Two"])
        bar.frame = CGRect(x: 0, y: 0, width: 320, height: bar.preferredHeight)
        bar.underlineHeight = 5
        bar.contentInsets = UIEdgeInsets(top: 0, left: 24, bottom: 0, right: 24)
        bar.tabSpacing = 16
        bar.adjustsFontForContentSizeCategory = false
        bar.separatorColor = nil
        bar.setSelectedIndex(1, animated: false)
        bar.layoutIfNeeded()

        #expect(bar.customSetSelectedCount == 2)
        #expect(bar.buttons.allSatisfy { !$0.adjustsFontForContentSizeCategory })

        let stack = try #require(
            bar.subviews.compactMap { $0 as? UIScrollView }.first?.subviews.compactMap { $0 as? UIStackView }.first
        )
        #expect(stack.spacing == 16)
        #expect(stack.layoutMargins == UIEdgeInsets(top: 0, left: 24, bottom: 0, right: 24))

        // Highlight feedback dims title alpha while pressed.
        bar.buttons[0].isHighlighted = true
        let label = try #require(bar.buttons[0].subviews.compactMap { $0 as? UILabel }.first)
        #expect(label.alpha < 1.0)
        bar.buttons[0].isHighlighted = false
        #expect(label.alpha == 1.0)
    }

    @Test("underlineWidth supports automatic, fixed, content, and tab modes")
    func underlineWidthModes() throws {
        let bar = makeLaidOutBar(titles: ["Home", "Notifications"])
        bar.setSelectedIndex(1, animated: false)
        bar.layoutIfNeeded()

        let autoWidth = try #require(underlineView(in: bar)).frame.width
        #expect(abs(autoWidth - 28) < 0.5)

        bar.underlineWidth = .fixed(44)
        bar.layoutIfNeeded()
        #expect(abs(try #require(underlineView(in: bar)).frame.width - 44) < 0.5)

        bar.underlineWidth = .content(padding: 4)
        bar.layoutIfNeeded()
        let expectedContent = bar.buttons[1].contentWidth + 8
        #expect(abs(try #require(underlineView(in: bar)).frame.width - expectedContent) < 0.5)

        bar.underlineWidth = .tab(inset: 6)
        bar.layoutIfNeeded()
        let expectedTab = bar.buttons[1].bounds.width - 12
        #expect(abs(try #require(underlineView(in: bar)).frame.width - expectedTab) < 0.5)
    }

    @Test("TabItem supports icons, attributed titles, live badges, and RTL layout")
    func tabItemIconsBadgesAndAttributedTitles() throws {
        let icon = UIImage(systemName: "star")
        let selectedIcon = UIImage(systemName: "star.fill")
        let attributed = NSAttributedString(
            string: "Featured",
            attributes: [.foregroundColor: UIColor.systemPurple]
        )

        let bar = UnderlineTabBarView(items: [
            UnderlineTabBarView.TabItem(title: "Feed", image: icon, selectedImage: selectedIcon, badge: "9"),
            UnderlineTabBarView.TabItem(attributedTitle: attributed),
        ])
        bar.badgeBackgroundColor = .systemGreen
        bar.badgeTextColor = .black
        bar.frame = CGRect(x: 0, y: 0, width: 320, height: bar.preferredHeight)
        bar.layoutIfNeeded()

        #expect(bar.buttons.count == 2)
        #expect(bar.buttons[0].accessibilityLabel == "Feed, 9")
        #expect(bar.buttons[1].accessibilityLabel == "Featured")

        let firstIconView = try #require(bar.buttons[0].subviews.compactMap { $0 as? UIImageView }.first)
        #expect(firstIconView.image == selectedIcon)
        #expect(!firstIconView.isHidden)

        // Clearing badge updates accessibilityLabel and shrinks intrinsic width.
        let widthWithBadge = bar.buttons[0].intrinsicContentSize.width
        bar.setBadge(nil, at: 0)
        #expect(bar.buttons[0].accessibilityLabel == "Feed")
        #expect(bar.buttons[0].intrinsicContentSize.width < widthWithBadge)

        // Updating an item in place preserves selection and applies new title/badge.
        bar.setItem(UnderlineTabBarView.TabItem(title: "Updates", badge: "12"), at: 1)
        #expect(bar.buttons[1].accessibilityLabel == "Updates, 12")

        // RTL places icon to the right of badge/title inside the button.
        bar.semanticContentAttribute = .forceRightToLeft
        bar.setBadge("4", at: 0)
        bar.layoutIfNeeded()
        let iconFrame = firstIconView.frame
        let titleLabel = try #require(bar.buttons[0].subviews.compactMap { $0 as? UILabel }.first)
        #expect(iconFrame.minX >= titleLabel.frame.maxX)
    }

    @Test("preferredHeight grows for large fonts when Dynamic Type is enabled")
    func preferredHeightGrowsForLargeFont() {
        let bar = makeLaidOutBar(titles: ["Home", "Explore"])
        #expect(bar.preferredHeight == 46)

        bar.titleFont = .systemFont(ofSize: 40, weight: .bold)
        #expect(bar.preferredHeight > 46)

        bar.adjustsFontForContentSizeCategory = false
        #expect(bar.preferredHeight == 46)
    }
}
