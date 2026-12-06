import SwiftUI
import UIKit

/// Admit horizontal intent before recognizing, leaving vertical scrolls and
/// the system edge-back gesture to their native recognizers.
struct HorizontalPanGesture: UIGestureRecognizerRepresentable {
    var enabled = true
    var minimumHorizontalRatio: CGFloat = 1.25
    var arbitratesVerticalScroll = false
    var debugLabel = ""
    var changed: (CGSize, CGSize) -> Void = { _, _ in }
    var ended: (CGSize, CGSize, Bool) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        context.coordinator.minimumHorizontalRatio = minimumHorizontalRatio
        context.coordinator.arbitratesVerticalScroll = arbitratesVerticalScroll
        context.coordinator.debugLabel = debugLabel
        pan.delegate = context.coordinator
        pan.cancelsTouchesInView = true
        return pan
    }
    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.minimumHorizontalRatio = minimumHorizontalRatio
        context.coordinator.arbitratesVerticalScroll = arbitratesVerticalScroll
        context.coordinator.debugLabel = debugLabel
        // Never cancel an admitted touch simply because SwiftUI refreshed its state.
        if recognizer.state != .began && recognizer.state != .changed { recognizer.isEnabled = enabled }
    }
    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let t = recognizer.translation(in: recognizer.view)
        let v = recognizer.velocity(in: recognizer.view)
        let translation = CGSize(width: t.x, height: t.y)
        let velocity = CGSize(width: v.x, height: v.y)
        if recognizer.state != .changed {
            context.coordinator.trace("action state=\(recognizer.state.rawValue) t=\(translation) v=\(velocity)")
        }
        if recognizer.state == .began || recognizer.state == .changed { changed(translation, velocity) }
        if recognizer.state == .ended || recognizer.state == .cancelled {
            ended(translation, velocity, recognizer.state == .cancelled)
        }
    }
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var minimumHorizontalRatio: CGFloat = 1.25
        var arbitratesVerticalScroll = false
        var debugLabel = ""
        private weak var touchOriginView: UIView?

        func trace(_ message: String) {
            #if DEBUG
            if !debugLabel.isEmpty { NSLog("[RetroDatePan] %@ %@", debugLabel, message) }
            #endif
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let v = pan.velocity(in: pan.view), t = pan.translation(in: pan.view)
            let edgeBack = v.x > 0 && pan.location(in: nil).x < 24
            // SwiftUI hosts this recognizer above the ScrollView and can ask
            // shouldBegin before its translation sample is populated. A zero
            // translation must not veto an already directional velocity sample.
            let hasTranslation = abs(t.x) + abs(t.y) > 0
            let translationAdmits = !hasTranslation || abs(t.x) > abs(t.y) * minimumHorizontalRatio
            let admitted = !edgeBack && abs(v.x) > abs(v.y) * minimumHorizontalRatio && translationAdmits
            trace("begin=\(admitted) edge=\(edgeBack) translationAvailable=\(hasTranslation) t=\(t) v=\(v) view=\(String(describing: pan.view.map { type(of: $0) }))")
            return admitted
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            touchOriginView = touch.view
            var view = touch.view
            var classes: [String] = []
            while let current = view {
                classes.append(String(describing: type(of: current)))
                if current is CaptureShutter.ShutterControl || current is ReelTouchOwningView {
                    trace("receive=false x=\(touch.location(in: nil)) classes=\(classes.joined(separator: "/"))")
                    return false
                }
                view = current.superview
            }
            trace("receive=true x=\(touch.location(in: nil)) classes=\(classes.joined(separator: "/"))")
            return true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            guard arbitratesVerticalScroll, let scroll = otherGestureRecognizer.view as? UIScrollView,
                  otherGestureRecognizer === scroll.panGestureRecognizer else { return false }
            // UIGestureRecognizerRepresentable's view is the navigation host,
            // not the card. Scope precedence to the accepted touch's hierarchy.
            let ancestor = touchOriginView?.isDescendant(of: scroll) == true
            let vertical = scroll.alwaysBounceVertical || scroll.contentSize.height > scroll.bounds.height + 1
            let horizontal = scroll.alwaysBounceHorizontal || scroll.contentSize.width > scroll.bounds.width + 1
            let waits = ancestor && vertical && !horizontal
            trace("scroll-waits=\(waits) ancestor=\(ancestor) vertical=\(vertical) horizontal=\(horizontal) scroll=\(type(of: scroll)) size=\(scroll.contentSize) bounds=\(scroll.bounds.size)")
            // This dynamic requirement belongs to our recognizer's delegate.
            // A vertical stroke fails horizontal admission immediately, freeing
            // the native scroll pan; a deliberate horizontal stroke owns its axis.
            return waits
        }
    }
}

/// A media control that keeps its acquired touch outside its visible bounds.
protocol ReelTouchOwningView: AnyObject {}
