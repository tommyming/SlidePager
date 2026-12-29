import UIKit

/// A single tab: an optional icon, title (plain or attributed), and badge pill
/// that highlights when selected.
final class TabButton: UIControl {
    private static let horizontalPadding: CGFloat = 16
    private static let verticalPadding: CGFloat = 11
    private static let elementSpacing: CGFloat = 6

    private let titleLabel = UILabel()
    private let iconImageView = UIImageView()
    private let badgeContainer = UIView()
    private let badgeLabel = UILabel()

    private(set) var item: UnderlineTabBarView.TabItem

    /// Called with the button's index on tap.
    var onSelect: ((Int) -> Void)?

    var titleFont: UIFont = .systemFont(ofSize: 15, weight: .semibold) {
        didSet {
            titleLabel.font = titleFont
            invalidateIntrinsicContentSize()
            setNeedsLayout()
        }
    }

    var textColor: UIColor = .secondaryLabel {
        didSet { updateAppearance() }
    }

    var selectedTextColor: UIColor = .label {
        didSet { updateAppearance() }
    }

    var badgeBackgroundColor: UIColor = .systemRed {
        didSet { badgeContainer.backgroundColor = badgeBackgroundColor }
    }

    var badgeTextColor: UIColor = .white {
        didSet { badgeLabel.textColor = badgeTextColor }
    }

    var badgeFont: UIFont = .systemFont(ofSize: 11, weight: .bold) {
        didSet {
            badgeLabel.font = badgeFont
            invalidateIntrinsicContentSize()
            setNeedsLayout()
        }
    }

    var adjustsFontForContentSizeCategory: Bool = true {
        didSet {
            titleLabel.adjustsFontForContentSizeCategory = adjustsFontForContentSizeCategory
            badgeLabel.adjustsFontForContentSizeCategory = adjustsFontForContentSizeCategory
            invalidateIntrinsicContentSize()
            setNeedsLayout()
        }
    }

    /// Measured width of the visible content inside the tab (excluding horizontal padding).
    var contentWidth: CGFloat {
        measuredContentSize().width
    }

    convenience init(title: String, index: Int) {
        self.init(item: UnderlineTabBarView.TabItem(title: title), index: index)
    }

    init(item: UnderlineTabBarView.TabItem, index: Int) {
        self.item = item
        super.init(frame: .zero)
        tag = index
        isAccessibilityElement = true
        accessibilityTraits = .button

        titleLabel.font = titleFont
        titleLabel.adjustsFontForContentSizeCategory = adjustsFontForContentSizeCategory
        titleLabel.textAlignment = .center
        addSubview(titleLabel)

        iconImageView.contentMode = .scaleAspectFit
        iconImageView.isUserInteractionEnabled = false
        addSubview(iconImageView)

        badgeContainer.backgroundColor = badgeBackgroundColor
        badgeContainer.isUserInteractionEnabled = false
        badgeContainer.clipsToBounds = true
        addSubview(badgeContainer)

        badgeLabel.font = badgeFont
        badgeLabel.textColor = badgeTextColor
        badgeLabel.textAlignment = .center
        badgeLabel.adjustsFontForContentSizeCategory = adjustsFontForContentSizeCategory
        badgeContainer.addSubview(badgeLabel)

        applyItem()
        addTarget(self, action: #selector(tapped), for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func update(item: UnderlineTabBarView.TabItem) {
        self.item = item
        applyItem()
    }

    @objc private func tapped() {
        onSelect?(tag)
    }

    override var isSelected: Bool {
        didSet {
            updateAppearance()
            accessibilityTraits = isSelected ? [.button, .selected] : .button
        }
    }

    override var isHighlighted: Bool {
        didSet {
            let alpha: CGFloat = isHighlighted ? 0.55 : 1.0
            titleLabel.alpha = alpha
            iconImageView.alpha = alpha
            badgeContainer.alpha = alpha
        }
    }

    override var intrinsicContentSize: CGSize {
        let content = measuredContentSize()
        return CGSize(
            width: content.width + Self.horizontalPadding * 2,
            height: content.height + Self.verticalPadding * 2
        )
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let iconSize = currentIconSize()
        let titleSize = currentTitleSize()
        let badgeSize = currentBadgeSize()

        let hasIcon = iconSize.width > 0
        let hasTitle = titleSize.width > 0
        let hasBadge = badgeSize.width > 0

        iconImageView.isHidden = !hasIcon
        titleLabel.isHidden = !hasTitle
        badgeContainer.isHidden = !hasBadge

        var parts: [(view: UIView, size: CGSize)] = []
        if hasIcon { parts.append((iconImageView, iconSize)) }
        if hasTitle { parts.append((titleLabel, titleSize)) }
        if hasBadge { parts.append((badgeContainer, badgeSize)) }
        guard !parts.isEmpty else { return }

        if effectiveUserInterfaceLayoutDirection == .rightToLeft {
            parts.reverse()
        }

        let totalWidth = parts.reduce(CGFloat(0)) { $0 + $1.size.width }
            + Self.elementSpacing * CGFloat(max(0, parts.count - 1))
        var x = (bounds.width - totalWidth) / 2
        let midY = bounds.height / 2

        for part in parts {
            let frame = CGRect(
                x: x,
                y: midY - part.size.height / 2,
                width: part.size.width,
                height: part.size.height
            )
            part.view.frame = frame
            x += part.size.width + Self.elementSpacing
        }

        if hasBadge {
            badgeContainer.layer.cornerRadius = badgeSize.height / 2
            badgeLabel.frame = badgeContainer.bounds
        }
    }

    private func applyItem() {
        if let attributed = item.attributedTitle {
            titleLabel.attributedText = attributed
        } else {
            titleLabel.attributedText = nil
            titleLabel.text = item.title
        }

        let badge = item.badge
        let hasBadge = !(badge?.isEmpty ?? true)
        badgeLabel.text = hasBadge ? badge : nil
        badgeContainer.isHidden = !hasBadge

        let labelText = item.attributedTitle?.string ?? item.title
        switch (labelText?.isEmpty == false ? labelText : nil, hasBadge ? badge : nil) {
        case (let text?, let badge?):
            accessibilityLabel = "\(text), \(badge)"
        case (let text?, nil):
            accessibilityLabel = text
        case (nil, let badge?):
            accessibilityLabel = badge
        case (nil, nil):
            accessibilityLabel = nil
        }

        updateAppearance()
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    private func updateAppearance() {
        let color = isSelected ? selectedTextColor : textColor
        if item.attributedTitle == nil {
            titleLabel.textColor = color
        }
        let activeImage = isSelected ? (item.selectedImage ?? item.image) : item.image
        iconImageView.image = activeImage
        iconImageView.tintColor = color
        iconImageView.isHidden = (activeImage == nil)
    }

    private func currentIconSize() -> CGSize {
        guard let image = isSelected ? (item.selectedImage ?? item.image) : item.image else {
            return .zero
        }
        return image.size
    }

    private func currentTitleSize() -> CGSize {
        if let attributed = item.attributedTitle, attributed.length > 0 {
            return titleLabel.intrinsicContentSize
        }
        if let text = item.title, !text.isEmpty {
            return titleLabel.intrinsicContentSize
        }
        return .zero
    }

    private func currentBadgeSize() -> CGSize {
        guard let badge = item.badge, !badge.isEmpty else { return .zero }
        let textSize = badgeLabel.intrinsicContentSize
        let height = max(18, ceil(textSize.height) + 4)
        let width = max(height, ceil(textSize.width) + 10)
        return CGSize(width: width, height: height)
    }

    private func measuredContentSize() -> CGSize {
        let iconSize = currentIconSize()
        let titleSize = currentTitleSize()
        let badgeSize = currentBadgeSize()

        let widths = [iconSize.width, titleSize.width, badgeSize.width].filter { $0 > 0 }
        let totalWidth = widths.reduce(0, +) + Self.elementSpacing * CGFloat(max(0, widths.count - 1))
        let maxHeight = max(iconSize.height, max(titleSize.height, badgeSize.height))
        return CGSize(width: totalWidth, height: maxHeight)
    }
}

/// The default tab bar: a horizontally scrollable row of titles with a
/// sliding underline indicator (Twitter/Instagram profile style).
///
/// All styling properties are `open` and can be changed at any time, including
/// from another module. Provide any other view conforming to `SlidePagerTabBar`
/// for a fully custom look.
open class UnderlineTabBarView: UIView, SlidePagerTabBar {
    /// How tabs share the bar's width.
    public enum Distribution: Equatable, Sendable {
        /// Tabs size to their titles and pack from the leading edge. Extra tabs scroll.
        case leading
        /// Tabs share the bar width equally.
        case fillEqually
    }

    /// How the width of the sliding underline indicator is calculated.
    public enum UnderlineWidth: Equatable, Sendable {
        /// Compact pill width (`min(28, max(12, tabWidth - 16))`), the default.
        case automatic
        /// Exact fixed width in points.
        case fixed(CGFloat)
        /// Matches the tab's content (icon + title + badge) width, plus optional horizontal padding.
        case content(padding: CGFloat = 0)
        /// Matches the full tab button width, inset on both sides.
        case tab(inset: CGFloat = 0)
    }

    /// Rich configuration for a single tab (plain or attributed title, icon, and badge).
    public struct TabItem: Equatable {
        public var title: String?
        public var attributedTitle: NSAttributedString?
        public var image: UIImage?
        public var selectedImage: UIImage?
        public var badge: String?

        var hasRichContent: Bool {
            attributedTitle != nil || image != nil || selectedImage != nil || !(badge?.isEmpty ?? true)
        }

        public init(
            title: String? = nil,
            attributedTitle: NSAttributedString? = nil,
            image: UIImage? = nil,
            selectedImage: UIImage? = nil,
            badge: String? = nil
        ) {
            self.title = title
            self.attributedTitle = attributedTitle
            self.image = image
            self.selectedImage = selectedImage
            self.badge = badge
        }
    }

    open var preferredHeight: CGFloat {
        guard adjustsFontForContentSizeCategory else { return 46 }
        let tallestButton = buttons.map(\.intrinsicContentSize.height).max() ?? 0
        return max(46, ceil(tallestButton))
    }

    open var onSelection: ((Int) -> Void)?

    /// The color of the sliding underline.
    open var underlineColor: UIColor = .systemBlue {
        didSet { underlineView.backgroundColor = underlineColor }
    }

    /// How the underline width is sized relative to each tab.
    open var underlineWidth: UnderlineWidth = .automatic {
        didSet {
            guard underlineWidth != oldValue else { return }
            setNeedsLayout()
        }
    }

    open var titleFont: UIFont = .systemFont(ofSize: 15, weight: .semibold) {
        didSet {
            buttons.forEach { $0.titleFont = titleFont }
            invalidateTabLayout()
        }
    }

    open var tabTitleColor: UIColor = .secondaryLabel {
        didSet { buttons.forEach { $0.textColor = tabTitleColor } }
    }

    open var selectedTabTitleColor: UIColor = .label {
        didSet { buttons.forEach { $0.selectedTextColor = selectedTabTitleColor } }
    }

    /// Background color of tab badge pills.
    open var badgeBackgroundColor: UIColor = .systemRed {
        didSet { buttons.forEach { $0.badgeBackgroundColor = badgeBackgroundColor } }
    }

    /// Text color of tab badge pills.
    open var badgeTextColor: UIColor = .white {
        didSet { buttons.forEach { $0.badgeTextColor = badgeTextColor } }
    }

    /// Font used for tab badge pills.
    open var badgeFont: UIFont = .systemFont(ofSize: 11, weight: .bold) {
        didSet {
            buttons.forEach { $0.badgeFont = badgeFont }
            invalidateTabLayout()
        }
    }

    /// `.leading` packs title-sized tabs from the leading edge.
    /// `.fillEqually` gives every tab the same width and fills the bar.
    open var distribution: Distribution = .leading {
        didSet {
            guard distribution != oldValue else { return }
            applyDistribution()
        }
    }

    /// Thickness of the sliding underline indicator (clamped to at least 1pt).
    open var underlineHeight: CGFloat = 3 {
        didSet {
            let resolved = max(1, underlineHeight)
            underlineView.layer.cornerRadius = resolved / 2
            setNeedsLayout()
        }
    }

    /// Padding around the row of tab buttons.
    open var contentInsets: UIEdgeInsets = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16) {
        didSet {
            stackView.layoutMargins = contentInsets
            invalidateTabLayout()
        }
    }

    /// Horizontal spacing between adjacent tab buttons.
    open var tabSpacing: CGFloat = 8 {
        didSet {
            stackView.spacing = tabSpacing
            invalidateTabLayout()
        }
    }

    /// Hairline separator color along the bottom edge, or `nil` to hide it.
    open var separatorColor: UIColor? = .separator {
        didSet {
            separatorView.backgroundColor = separatorColor
            separatorView.isHidden = (separatorColor == nil)
        }
    }

    /// Whether tab titles automatically scale with Dynamic Type.
    open var adjustsFontForContentSizeCategory: Bool = true {
        didSet {
            buttons.forEach { $0.adjustsFontForContentSizeCategory = adjustsFontForContentSizeCategory }
            invalidateTabLayout()
        }
    }

    private let scrollView = UIScrollView()
    private let stackView = UIStackView()
    private(set) var buttons: [TabButton] = []
    private let underlineView = UIView()
    private let separatorView = UIView()
    private(set) var selectedIndex: Int = 0
    private var selectionAnimationToken: Int = 0
    private(set) var isAnimatingSelection = false
    private var isTrackingTransition = false
    private var needsScrollSelectionIntoView = false
    private var fillWidthConstraint: NSLayoutConstraint?

    public convenience init(items: [TabItem], distribution: Distribution = .leading) {
        self.init(titles: [], distribution: distribution)
        reloadTabs(items: items)
    }

    public init(titles: [String], distribution: Distribution = .leading) {
        super.init(frame: .zero)
        backgroundColor = .systemBackground

        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.scrollsToTop = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        stackView.axis = .horizontal
        stackView.spacing = tabSpacing
        stackView.isLayoutMarginsRelativeArrangement = true
        stackView.layoutMargins = contentInsets
        stackView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stackView)

        separatorView.backgroundColor = separatorColor
        separatorView.isHidden = (separatorColor == nil)
        separatorView.isUserInteractionEnabled = false
        insertSubview(separatorView, belowSubview: scrollView)

        underlineView.backgroundColor = underlineColor
        underlineView.layer.cornerRadius = max(1, underlineHeight) / 2
        scrollView.addSubview(underlineView)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),

            stackView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            stackView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            stackView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            stackView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
        ])
        fillWidthConstraint = stackView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor)
        self.distribution = distribution
        applyDistribution()

        reloadTabs(titles: titles)
    }

    open override func didMoveToWindow() {
        super.didMoveToWindow()
        // The first selection happens before the bar has a width, so the
        // underline has nothing to sit under until this layout pass.
        setNeedsLayout()
    }

    open override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory {
            buttons.forEach { $0.invalidateIntrinsicContentSize() }
            invalidateTabLayout()
            superview?.setNeedsLayout()
        }
    }

    open override var semanticContentAttribute: UISemanticContentAttribute {
        didSet {
            scrollView.semanticContentAttribute = semanticContentAttribute
            stackView.semanticContentAttribute = semanticContentAttribute
            buttons.forEach { $0.semanticContentAttribute = semanticContentAttribute }
            invalidateTabLayout()
        }
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - SlidePagerTabBar & Rich Items

    var hasRichItems: Bool {
        buttons.contains { $0.item.hasRichContent }
    }

    func updateTitlesPreservingRichItems(_ titles: [String]) {
        guard buttons.count == titles.count, hasRichItems else {
            reloadTabs(titles: titles)
            return
        }
        for (index, title) in titles.enumerated() {
            var item = buttons[index].item
            if item.attributedTitle == nil {
                item.title = title
                buttons[index].update(item: item)
            }
        }
        invalidateTabLayout()
    }

    open func reloadTabs(titles: [String]) {
        reloadTabs(items: titles.map { TabItem(title: $0) })
    }

    /// Rebuilds the tab bar using rich `TabItem` entries (icons, badges, or attributed titles).
    open func reloadTabs(items: [TabItem]) {
        selectionAnimationToken += 1
        isAnimatingSelection = false
        isTrackingTransition = false
        buttons.forEach { $0.removeFromSuperview() }
        buttons = items.enumerated().map { index, item in
            let button = TabButton(item: item, index: index)
            button.titleFont = titleFont
            button.adjustsFontForContentSizeCategory = adjustsFontForContentSizeCategory
            button.textColor = tabTitleColor
            button.selectedTextColor = selectedTabTitleColor
            button.badgeBackgroundColor = badgeBackgroundColor
            button.badgeTextColor = badgeTextColor
            button.badgeFont = badgeFont
            button.semanticContentAttribute = semanticContentAttribute
            button.onSelect = { [weak self] selected in
                self?.onSelection?(selected)
            }
            stackView.addArrangedSubview(button)
            return button
        }
        invalidateTabLayout()
        if items.isEmpty {
            selectedIndex = 0
            needsScrollSelectionIntoView = false
            underlineView.frame = .zero
            return
        }
        setSelectedIndex(min(selectedIndex, items.count - 1), animated: false)
    }

    /// Updates the badge text for the tab at `index` (pass `nil` or `""` to hide).
    open func setBadge(_ badge: String?, at index: Int) {
        guard buttons.indices.contains(index) else { return }
        var item = buttons[index].item
        item.badge = badge
        buttons[index].update(item: item)
        invalidateTabLayout()
    }

    /// Replaces the `TabItem` at `index` without rebuilding the rest of the bar.
    open func setItem(_ item: TabItem, at index: Int) {
        guard buttons.indices.contains(index) else { return }
        buttons[index].update(item: item)
        invalidateTabLayout()
    }

    open func setSelectedIndex(_ index: Int, animated: Bool) {
        guard buttons.indices.contains(index) else { return }
        selectedIndex = index
        for (position, button) in buttons.enumerated() {
            button.isSelected = (position == index)
        }
        isTrackingTransition = false
        updateUnderline(animated: animated)
        scrollSelectionIntoView(animated: animated)
    }

    open func setTransitionProgress(from: Int, to: Int, progress: CGFloat) {
        guard buttons.indices.contains(from), buttons.indices.contains(to) else { return }
        let clamped = min(max(progress, 0), 1)
        let start = underlineFrame(for: from)
        let end = underlineFrame(for: to)
        guard start != .zero, end != .zero else { return }
        selectionAnimationToken += 1
        isAnimatingSelection = false
        // Stay in transition-tracking mode all the way through progress == 1
        // so layout passes triggered while the incoming page mounts do not snap
        // the indicator back to the previous `selectedIndex` before settle.
        isTrackingTransition = clamped > 0.001
        underlineView.layer.removeAllAnimations()
        underlineView.frame = CGRect(
            x: start.minX + (end.minX - start.minX) * clamped,
            y: start.minY,
            width: start.width + (end.width - start.width) * clamped,
            height: start.height
        )
    }

    // MARK: - Layout

    open override func layoutSubviews() {
        super.layoutSubviews()
        let hairline = 1 / max(1, traitCollection.displayScale)
        separatorView.frame = CGRect(x: 0, y: max(0, bounds.height - hairline), width: bounds.width, height: hairline)
        guard !isAnimatingSelection, !isTrackingTransition, bounds.width > 0 else { return }
        // Ensure the scroll view and stack view finish laying out buttons
        // before measuring the indicator's target frame.
        scrollView.layoutIfNeeded()
        stackView.layoutIfNeeded()
        if needsScrollSelectionIntoView {
            scrollSelectionIntoView(animated: false)
        }
        guard buttons.indices.contains(selectedIndex) else { return }
        let frame = underlineFrame(for: selectedIndex)
        guard frame.width > 0 else { return }
        underlineView.isHidden = false
        underlineView.frame = frame
    }

    private func invalidateTabLayout() {
        stackView.setNeedsLayout()
        scrollView.setNeedsLayout()
        setNeedsLayout()
    }

    private func applyDistribution() {
        switch distribution {
        case .leading:
            stackView.distribution = .fill
            fillWidthConstraint?.isActive = false
            scrollView.isScrollEnabled = true
            needsScrollSelectionIntoView = buttons.indices.contains(selectedIndex)
        case .fillEqually:
            stackView.distribution = .fillEqually
            fillWidthConstraint?.isActive = true
            scrollView.isScrollEnabled = false
            scrollView.contentOffset = .zero
            needsScrollSelectionIntoView = false
        }
        invalidateTabLayout()
    }

    private func underlineFrame(for index: Int) -> CGRect {
        guard buttons.indices.contains(index) else { return .zero }
        let button = buttons[index]
        let buttonWidth: CGFloat
        let midX: CGFloat
        if button.bounds.width > 0 {
            buttonWidth = button.bounds.width
            // `button.frame` is in the stack, not the scroll view. Convert so the
            // indicator sits on the tab it is following.
            midX = scrollView.convert(CGPoint(x: button.bounds.midX, y: 0), from: button).x
        } else if distribution == .fillEqually, bounds.width > 0 {
            let count = CGFloat(buttons.count)
            let available = bounds.width
                - stackView.layoutMargins.left
                - stackView.layoutMargins.right
                - stackView.spacing * max(0, count - 1)
            buttonWidth = max(0, available / count)
            guard buttonWidth > 0 else { return .zero }
            if effectiveUserInterfaceLayoutDirection == .rightToLeft {
                let trailingX = bounds.width - stackView.layoutMargins.right
                    - CGFloat(index) * (buttonWidth + stackView.spacing)
                midX = trailingX - buttonWidth / 2
            } else {
                let leadingX = stackView.layoutMargins.left
                    + CGFloat(index) * (buttonWidth + stackView.spacing)
                midX = leadingX + buttonWidth / 2
            }
        } else {
            buttonWidth = button.intrinsicContentSize.width
            guard buttonWidth > 0 else { return .zero }
            if effectiveUserInterfaceLayoutDirection == .rightToLeft {
                let totalWidth = stackView.layoutMargins.left
                    + stackView.layoutMargins.right
                    + buttons.reduce(0) { $0 + $1.intrinsicContentSize.width }
                    + stackView.spacing * CGFloat(max(0, buttons.count - 1))
                let containerWidth = max(bounds.width, totalWidth)
                var trailingX = containerWidth - stackView.layoutMargins.right
                for candidate in buttons.prefix(index) {
                    trailingX -= candidate.intrinsicContentSize.width + stackView.spacing
                }
                midX = trailingX - buttonWidth / 2
            } else {
                var x = stackView.layoutMargins.left
                for candidate in buttons.prefix(index) {
                    x += candidate.intrinsicContentSize.width + stackView.spacing
                }
                midX = x + buttonWidth / 2
            }
        }
        let width: CGFloat
        switch underlineWidth {
        case .automatic:
            width = min(28, max(12, buttonWidth - 16))
        case .fixed(let fixedWidth):
            width = max(1, fixedWidth)
        case .content(let padding):
            width = max(1, min(buttonWidth, button.contentWidth + padding * 2))
        case .tab(let inset):
            width = max(1, buttonWidth - inset * 2)
        }
        let height = max(1, underlineHeight)
        return CGRect(x: midX - width / 2, y: bounds.height - height, width: width, height: height)
    }

    private func updateUnderline(animated: Bool) {
        guard bounds.width > 0, buttons.indices.contains(selectedIndex) else { return }
        let target = underlineFrame(for: selectedIndex)
        guard target != .zero else { return }
        selectionAnimationToken += 1
        let token = selectionAnimationToken
        if animated && !UIAccessibility.isReduceMotionEnabled, underlineView.frame != .zero {
            isAnimatingSelection = true
            UIView.animate(
                withDuration: 0.25,
                delay: 0,
                options: [.curveEaseInOut, .beginFromCurrentState],
                animations: { self.underlineView.frame = target },
                completion: { [weak self] _ in
                    guard let self, self.selectionAnimationToken == token else { return }
                    self.isAnimatingSelection = false
                }
            )
        } else {
            isAnimatingSelection = false
            underlineView.layer.removeAllAnimations()
            underlineView.frame = target
        }
    }

    private func scrollSelectionIntoView(animated: Bool) {
        guard buttons.indices.contains(selectedIndex),
              scrollView.bounds.width > 0,
              buttons[selectedIndex].bounds.width > 0,
              scrollView.contentSize.width > 0
        else {
            needsScrollSelectionIntoView = buttons.indices.contains(selectedIndex)
            return
        }
        needsScrollSelectionIntoView = false
        let button = buttons[selectedIndex]
        let buttonMidX = scrollView.convert(CGPoint(x: button.bounds.midX, y: 0), from: button).x
        let targetX = buttonMidX - scrollView.bounds.width / 2
        let maxX = max(0, scrollView.contentSize.width - scrollView.bounds.width)
        let x = min(max(0, targetX), maxX)
        scrollView.setContentOffset(CGPoint(x: x, y: 0), animated: animated && !UIAccessibility.isReduceMotionEnabled)
    }
}
