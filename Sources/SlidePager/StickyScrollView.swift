import ObjectiveC
import UIKit

/// The outer, vertical scroll view that hosts the header, tab bar, and pages.
///
/// Two hooks make a drag that starts inside `UIPageViewController` collapse
/// the header:
///
/// - `gestureRecognizerShouldBegin(_:)` ignores predominantly horizontal pans
///   so page swipes stay with the page view controller. It does *not* defer to
///   `UIScrollView`'s implementation: that returns false when the touch is
///   inside a descendant scroll view, which is exactly this drag.
/// - Failure requirements against other pans are refused. `UIScrollViewPanGestureRecognizer`
///   otherwise forces the outer pan to wait for the page controller's pan,
///   and that pan never fails for a vertical drag — so the header never moves.
///   `StickyPanBypass` does the same for the private pan subclass, which
///   ignores the delegate.
final class StickyScrollView: UIScrollView, UIGestureRecognizerDelegate {
    override init(frame: CGRect) {
        super.init(frame: frame)
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        scrollsToTop = false
        contentInsetAdjustmentBehavior = .never
        alwaysBounceVertical = true
        isDirectionalLockEnabled = true
        // Don't hold touches while deciding to scroll. The page controller's
        // own scroll view already delays them; delaying again drops the
        // vertical drag that should collapse the header.
        delaysContentTouches = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === panGestureRecognizer else {
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }
        let velocity = panGestureRecognizer.velocity(in: self)
        if ScrollRules.isPredominantlyHorizontal(velocity) { return false }
        // A scrolled page must pan like a normal scroll view. Starting the
        // outer pan here moves the page under the finger and the content jumps.
        if let allowsVerticalPan, !allowsVerticalPan(velocity) { return false }
        return true
    }

    /// Return false when a vertical pan should be left to the current page.
    var allowsVerticalPan: ((CGPoint) -> Bool)?

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        guard gestureRecognizer === panGestureRecognizer else { return false }
        guard otherGestureRecognizer is UIPanGestureRecognizer else { return false }
        if otherGestureRecognizer is UIScreenEdgePanGestureRecognizer { return false }
        if let otherView = otherGestureRecognizer.view {
            return otherView.isDescendant(of: self)
        }
        return true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        false
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        false
    }
}

/// A vertical pan attached to the page area. It drives header collapse when a
/// drag starts on `UIPageViewController` and the outer scroll view's own pan
/// does not get the touch.
///
/// Recognizes alongside the page controller's pan. A clearly horizontal
/// translation cancels it so paging is left alone.
final class HeaderCollapsePan: UIPanGestureRecognizer, UIGestureRecognizerDelegate {
    var onTouchDown: (() -> Void)?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        delegate = self
        name = StickyPanBypass.collapsePanName
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        onTouchDown?()
        super.touchesBegan(touches, with: event)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        !ScrollRules.isPredominantlyHorizontal(velocity(in: view))
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        if otherGestureRecognizer is UIScreenEdgePanGestureRecognizer { return false }
        if let sticky = StickyPanBypass.enclosingStickyScrollView(of: view),
           let otherView = otherGestureRecognizer.view {
            return otherView.isDescendant(of: sticky)
        }
        return true
    }

    func cancelForPaging() {
        state = .cancelled
    }
}

/// Stops `UIScrollView`'s private pan subclass from installing a failure
/// requirement between the outer sticky pan and a page / page-controller pan.
///
/// The delegate methods above are not enough: the pan subclass implements
/// `shouldRequireFailureOfGestureRecognizer:` itself, and a YES from a
/// subclass is guaranteed to create the requirement even when both delegates
/// return NO. The hook calls through for every other pair of recognizers.
/// Box stored on a page or paging scroll view. The scroll view must stay the
/// delegate of its own pan (UIKit asserts otherwise), so the yield decision
/// is consulted from a hooked `gestureRecognizerShouldBegin` instead.
final class PanBeginPolicy: NSObject {
    let shouldBegin: (UIPanGestureRecognizer) -> Bool
    init(_ shouldBegin: @escaping (UIPanGestureRecognizer) -> Bool) {
        self.shouldBegin = shouldBegin
    }
}

/// Policy installed on a paging scroll view and consulted for any horizontally
/// scrollable descendant `UIScrollView` (e.g., carousels or orthogonal sections).
final class NestedHorizontalPolicy: NSObject {
    let shouldBegin: (UIScrollView, UIPanGestureRecognizer) -> Bool
    init(_ shouldBegin: @escaping (UIScrollView, UIPanGestureRecognizer) -> Bool) {
        self.shouldBegin = shouldBegin
    }
}

enum StickyPanBypass {
    private struct HookKey: Hashable {
        let cls: ObjectIdentifier
        let selector: Selector
    }

    static let collapsePanName = "SlidePager.headerCollapse"
    @MainActor private static var hookedFailureMethods = Set<HookKey>()
    @MainActor private static var hookedShouldBegin = Set<ObjectIdentifier>()
    @MainActor private static var inspectedShouldBegin = Set<ObjectIdentifier>()
    // Address is the associated-object key. The stored 0 is never written.
    // The gesture hook reads it synchronously, so it cannot hop to the main actor.
    nonisolated(unsafe) private static var policyKey: UInt8 = 0
    nonisolated(unsafe) private static var nestedHorizontalPolicyKey: UInt8 = 0
    private typealias FailureIMP = @convention(c) (Any, Selector, UIGestureRecognizer) -> Bool
    private typealias ShouldBeginIMP = @convention(c) (Any, Selector, UIGestureRecognizer) -> Bool
    private typealias ShouldTryToBeginIMP = @convention(c) (Any, Selector, AnyObject?) -> Bool

    @MainActor
    static func install(for pan: UIPanGestureRecognizer) {
        let cls: AnyClass = type(of: pan)
        hookFailure(startingAt: cls, NSSelectorFromString("shouldRequireFailureOfGestureRecognizer:"))
        hookFailure(startingAt: cls, NSSelectorFromString("shouldBeRequiredToFailByGestureRecognizer:"))
        hookShouldTryToBegin(startingAt: cls)
    }

    /// `shouldBegin` returning false keeps that scroll view's pan from claiming
    /// a vertical drag. The scroll view remains its pan's delegate.
    @MainActor
    static func setPolicy(on scrollView: UIScrollView, _ shouldBegin: @escaping (UIPanGestureRecognizer) -> Bool) {
        objc_setAssociatedObject(
            scrollView,
            &policyKey,
            PanBeginPolicy(shouldBegin),
            .OBJC_ASSOCIATION_RETAIN_NONATOMIC
        )
        hookShouldBegin(UIScrollView.self)
        hookShouldBeginHierarchy(startingAt: type(of: scrollView))
    }

    /// Removes any pan-begin policy associated with `scrollView` so removed
    /// pages do not stay bound to this pager if reused elsewhere.
    @MainActor
    static func clearPolicy(on scrollView: UIScrollView) {
        objc_setAssociatedObject(scrollView, &policyKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    /// Associates a nested horizontal pan-begin policy with `pagingScrollView`.
    /// Descendant horizontal scroll views consult it automatically so carousels
    /// scroll freely and yield cleanly to paging at their leading/trailing edges.
    @MainActor
    static func setNestedHorizontalPolicy(
        on pagingScrollView: UIScrollView,
        _ shouldBegin: @escaping (UIScrollView, UIPanGestureRecognizer) -> Bool
    ) {
        objc_setAssociatedObject(
            pagingScrollView,
            &nestedHorizontalPolicyKey,
            NestedHorizontalPolicy(shouldBegin),
            .OBJC_ASSOCIATION_RETAIN_NONATOMIC
        )
        hookShouldBegin(UIScrollView.self)
        hookShouldBeginHierarchy(startingAt: UICollectionView.self)
        hookShouldBeginHierarchy(startingAt: UITableView.self)
    }

    @MainActor
    static func clearNestedHorizontalPolicy(on pagingScrollView: UIScrollView) {
        objc_setAssociatedObject(pagingScrollView, &nestedHorizontalPolicyKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    @MainActor
    static func ensureShouldBeginHooked(for scrollView: UIScrollView) {
        hookShouldBegin(UIScrollView.self)
        hookShouldBeginHierarchy(startingAt: type(of: scrollView))
    }

    @MainActor
    static func enclosingStickyScrollView(of view: UIView?) -> StickyScrollView? {
        var current = view
        while let candidate = current {
            if let sticky = candidate as? StickyScrollView { return sticky }
            current = candidate.superview
        }
        return nil
    }

    @MainActor
    private static func hookShouldBegin(_ cls: AnyClass) {
        let sel = #selector(UIGestureRecognizerDelegate.gestureRecognizerShouldBegin(_:))
        guard let method = class_getInstanceMethod(cls, sel) else { return }
        replaceShouldBegin(method, selector: sel, owner: ObjectIdentifier(cls))
    }

    /// Walks the superclass chain up to (but not including) `UIScrollView` and
    /// hooks every class that directly overrides `gestureRecognizerShouldBegin`.
    @MainActor
    private static func hookShouldBeginHierarchy(startingAt leaf: AnyClass) {
        var current: AnyClass? = leaf
        while let cls = current, cls != UIScrollView.self {
            let id = ObjectIdentifier(cls)
            if inspectedShouldBegin.insert(id).inserted {
                hookShouldBeginIfDirectlyImplemented(cls)
            }
            current = class_getSuperclass(cls)
        }
    }

    @MainActor
    private static func hookShouldBeginIfDirectlyImplemented(_ cls: AnyClass) {
        var count: UInt32 = 0
        guard let methods = class_copyMethodList(cls, &count) else { return }
        defer { free(methods) }
        let sel = #selector(UIGestureRecognizerDelegate.gestureRecognizerShouldBegin(_:))
        for index in 0..<Int(count) where method_getName(methods[index]) == sel {
            replaceShouldBegin(methods[index], selector: sel, owner: ObjectIdentifier(cls))
            return
        }
    }

    @MainActor
    private static func replaceShouldBegin(_ method: Method, selector: Selector, owner: ObjectIdentifier) {
        guard hookedShouldBegin.insert(owner).inserted else { return }
        let original = unsafeBitCast(method_getImplementation(method), to: ShouldBeginIMP.self)
        let block: @convention(block) (Any, UIGestureRecognizer) -> Bool = { object, gesture in
            if let scrollView = object as? UIScrollView,
               gesture === scrollView.panGestureRecognizer,
               let pan = gesture as? UIPanGestureRecognizer {
                if let policy = objc_getAssociatedObject(scrollView, &policyKey) as? PanBeginPolicy,
                   !policy.shouldBegin(pan) {
                    return false
                }
                var ancestor = scrollView.superview
                while let candidate = ancestor {
                    if let paging = candidate as? UIScrollView,
                       let nestedPolicy = objc_getAssociatedObject(paging, &nestedHorizontalPolicyKey) as? NestedHorizontalPolicy {
                        if !nestedPolicy.shouldBegin(scrollView, pan) {
                            return false
                        }
                        break
                    }
                    ancestor = candidate.superview
                }
            }
            return original(object, selector, gesture)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    /// Gates `UIScrollViewPanGestureRecognizer._shouldTryToBeginWithEvent:` on
    /// `SlidePager`'s own outer paging scroll view (identified by having both
    /// `nestedHorizontalPolicyKey` and `policyKey` associated).
    ///
    /// UIKit's `_shouldTryToBeginWithEvent:` on an enclosing `_UIQueuingScrollView`
    /// cancels a descendant `_UIQueuingScrollView`'s touches before consulting
    /// `gestureRecognizerShouldBegin(_:)`. Returning `false` early when the
    /// paging scroll view's `PanBeginPolicy` yields prevents that cancellation so
    /// child `UIPageViewController` pans stay alive.
    @MainActor
    private static func hookShouldTryToBegin(startingAt leaf: AnyClass) {
        let selector = NSSelectorFromString("_shouldTryToBeginWithEvent:")
        guard let (owner, method) = directMethod(startingAt: leaf, selector: selector) else { return }
        let key = HookKey(cls: ObjectIdentifier(owner), selector: selector)
        guard hookedFailureMethods.insert(key).inserted else { return }
        let original = unsafeBitCast(method_getImplementation(method), to: ShouldTryToBeginIMP.self)
        let block: @convention(block) (Any, AnyObject?) -> Bool = { object, event in
            if let pan = object as? UIPanGestureRecognizer {
                let shouldYieldEarly = MainActor.assumeIsolated {
                    guard let scrollView = pan.view as? UIScrollView,
                          objc_getAssociatedObject(scrollView, &nestedHorizontalPolicyKey) != nil,
                          let policy = objc_getAssociatedObject(scrollView, &policyKey) as? PanBeginPolicy
                    else { return false }
                    return !policy.shouldBegin(pan)
                }
                if shouldYieldEarly {
                    return false
                }
            }
            return original(object, selector, event)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    @MainActor
    private static func hookFailure(startingAt leaf: AnyClass, _ selector: Selector) {
        guard let (owner, method) = directMethod(startingAt: leaf, selector: selector) else { return }
        let key = HookKey(cls: ObjectIdentifier(owner), selector: selector)
        guard hookedFailureMethods.insert(key).inserted else { return }
        let original = unsafeBitCast(method_getImplementation(method), to: FailureIMP.self)
        let block: @convention(block) (Any, UIGestureRecognizer) -> Bool = { object, other in
            let gesture = object as! UIGestureRecognizer
            if shouldYield(gesture, other) { return false }
            return original(object, selector, other)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    @MainActor
    private static func directMethod(startingAt leaf: AnyClass, selector: Selector) -> (AnyClass, Method)? {
        var current: AnyClass? = leaf
        while let cls = current {
            var count: UInt32 = 0
            if let methods = class_copyMethodList(cls, &count) {
                defer { free(methods) }
                for index in 0..<Int(count) where method_getName(methods[index]) == selector {
                    return (cls, methods[index])
                }
            }
            current = class_getSuperclass(cls)
        }
        return nil
    }

    /// `true` when one recognizer is the outer sticky pan (or its collapse pan)
    /// and the other is a descendant pan within the same `StickyScrollView`, so
    /// neither should be required to fail before the header can move.
    private static func shouldYield(_ a: UIGestureRecognizer, _ b: UIGestureRecognizer) -> Bool {
        // Gesture hooks run synchronously on the main thread.
        MainActor.assumeIsolated {
            if a is UIScreenEdgePanGestureRecognizer || b is UIScreenEdgePanGestureRecognizer {
                return false
            }
            if a.name == collapsePanName || b.name == collapsePanName {
                let collapse = a.name == collapsePanName ? a : b
                let other = a.name == collapsePanName ? b : a
                if let sticky = enclosingStickyScrollView(of: collapse.view),
                   let otherView = other.view {
                    return otherView.isDescendant(of: sticky)
                }
                return true
            }
            let aOuter = a.view as? StickyScrollView
            let bOuter = b.view as? StickyScrollView
            guard (aOuter != nil) != (bOuter != nil) else { return false }
            let outer = aOuter ?? bOuter!
            let inner = aOuter != nil ? b : a
            guard inner is UIPanGestureRecognizer else { return false }
            if let innerView = inner.view {
                return innerView.isDescendant(of: outer)
            }
            return true
        }
    }
}
