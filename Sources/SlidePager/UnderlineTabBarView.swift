import UIKit

/// A single tab: a title that highlights when selected.
final class TabButton: UIControl {
    private let titleLabel = UILabel()

    /// Called with the button's index on tap.
    var onSelect: ((Int) -> Void)?

    var titleFont: UIFont = .systemFont(ofSize: 15, weight: .semibold) {
        didSet {
            titleLabel.font = titleFont
            invalidateIntrinsicContentSize()
        }
    }

    var textColor: UIColor = .secondaryLabel {
        didSet { updateAppearance() }
    }

    var selectedTextColor: UIColor = .label {
        didSet { updateAppearance() }
    }

    var adjustsFontForContentSizeCategory: Bool = true {
        didSet {
            titleLabel.adjustsFontForContentSizeCategory = adjustsFontForContentSizeCategory
            invalidateIntrinsicContentSize()
        }
    }

    init(title: String, index: Int) {
        super.init(frame: .zero)
        tag = index
        isAccessibilityElement = true
        accessibilityLabel = title
        accessibilityTraits = .button

        titleLabel.text = title
        titleLabel.font = titleFont
        titleLabel.adjustsFontForContentSizeCategory = adjustsFontForContentSizeCategory
        titleLabel.textAlignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleLabel)
        let topPadding = titleLabel.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 11)
        topPadding.priority = .defaultHigh
        let bottomPadding = titleLabel.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -11)
        bottomPadding.priority = .defaultHigh
        NSLayoutConstraint.activate([
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            topPadding,
            bottomPadding,
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
        ])
        updateAppearance()
        addTarget(self, action: #selector(tapped), for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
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
            titleLabel.alpha = isHighlighted ? 0.55 : 1.0
        }
    }

    override var intrinsicContentSize: CGSize {
        let size = titleLabel.intrinsicContentSize
        return CGSize(width: size.width + 32, height: size.height + 22)
    }

    private func updateAppearance() {
        titleLabel.textColor = isSelected ? selectedTextColor : textColor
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
    public enum Distribution: Equatable {
        /// Tabs size to their titles and pack from the leading edge. Extra tabs scroll.
        case leading
        /// Tabs share the bar width equally.
        case fillEqually
    }
    open var preferredHeight: CGFloat { 46 }

    open var onSelection: ((Int) -> Void)?

    /// The color of the sliding underline.
    open var underlineColor: UIColor = .systemBlue {
        didSet { underlineView.backgroundColor = underlineColor }
    }

    open var titleFont: UIFont = .systemFont(ofSize: 15, weight: .semibold) {
        didSet {
            buttons.forEach { $0.titleFont = titleFont }
            stackView.setNeedsLayout()
            scrollView.setNeedsLayout()
            setNeedsLayout()
        }
    }

    open var tabTitleColor: UIColor = .secondaryLabel {
        didSet { buttons.forEach { $0.textColor = tabTitleColor } }
    }

    open var selectedTabTitleColor: UIColor = .label {
        didSet { buttons.forEach { $0.selectedTextColor = selectedTabTitleColor } }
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
            stackView.setNeedsLayout()
            scrollView.setNeedsLayout()
            setNeedsLayout()
        }
    }

    /// Horizontal spacing between adjacent tab buttons.
    open var tabSpacing: CGFloat = 8 {
        didSet {
            stackView.spacing = tabSpacing
            stackView.setNeedsLayout()
            scrollView.setNeedsLayout()
            setNeedsLayout()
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
            stackView.setNeedsLayout()
            scrollView.setNeedsLayout()
            setNeedsLayout()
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
            stackView.setNeedsLayout()
            scrollView.setNeedsLayout()
            setNeedsLayout()
        }
    }

    open override var semanticContentAttribute: UISemanticContentAttribute {
        didSet {
            scrollView.semanticContentAttribute = semanticContentAttribute
            stackView.semanticContentAttribute = semanticContentAttribute
            stackView.setNeedsLayout()
            scrollView.setNeedsLayout()
            setNeedsLayout()
        }
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - SlidePagerTabBar

    open func reloadTabs(titles: [String]) {
        selectionAnimationToken += 1
        isAnimatingSelection = false
        isTrackingTransition = false
        buttons.forEach { $0.removeFromSuperview() }
        buttons = titles.enumerated().map { index, title in
            let button = TabButton(title: title, index: index)
            button.titleFont = titleFont
            button.adjustsFontForContentSizeCategory = adjustsFontForContentSizeCategory
            button.textColor = tabTitleColor
            button.selectedTextColor = selectedTabTitleColor
            button.onSelect = { [weak self] selected in
                self?.onSelection?(selected)
            }
            stackView.addArrangedSubview(button)
            return button
        }
        stackView.setNeedsLayout()
        scrollView.setNeedsLayout()
        setNeedsLayout()
        if titles.isEmpty {
            selectedIndex = 0
            needsScrollSelectionIntoView = false
            underlineView.frame = .zero
            return
        }
        setSelectedIndex(min(selectedIndex, titles.count - 1), animated: false)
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
        stackView.setNeedsLayout()
        scrollView.setNeedsLayout()
        setNeedsLayout()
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
        let width = min(28, max(12, buttonWidth - 16))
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
