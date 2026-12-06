import SwiftUI
import UIKit

/// Acquires on touch-down, so an upward excursion cannot transfer the scrub to
/// the enclosing vertical feed. UIKit keeps delivering this touch off bounds.
struct ReelScrubber: UIViewRepresentable {
    var fraction: Double
    var enabled: Bool
    var identifier: String
    var began: (Double) -> Void
    var moved: (Double) -> Void
    var ended: (Bool) -> Void
    func makeUIView(context: Context) -> Surface { Surface() }
    func updateUIView(_ view: Surface, context: Context) {
        view.progress = fraction; view.available = enabled
        view.began = began; view.moved = moved; view.ended = ended
        view.accessibilityIdentifier = identifier
        view.accessibilityValue = "\(Int(max(0, min(1, fraction)) * 100)) percent"
        view.setNeedsLayout()
    }
    final class Surface: UIView, ReelTouchOwningView {
        var progress = 0.0
        var available = true
        var began: (Double) -> Void = { _ in }
        var moved: (Double) -> Void = { _ in }
        var ended: (Bool) -> Void = { _ in }
        private let track = CALayer(), fill = CALayer()
        private var touch: OwnedTouch!
        override init(frame: CGRect) {
            super.init(frame: frame)
            isAccessibilityElement = true; accessibilityLabel = "Video position"; accessibilityTraits = [.adjustable]
            track.backgroundColor = UIColor.white.withAlphaComponent(0.3).cgColor
            fill.backgroundColor = UIColor.white.cgColor
            layer.addSublayer(track); layer.addSublayer(fill)
            touch = OwnedTouch(target: self, action: #selector(handle(_:)))
            addGestureRecognizer(touch)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            let thickness: CGFloat = touch.state == .began || touch.state == .changed ? 4 : 2
            track.frame = CGRect(x: 0, y: (bounds.height - thickness) / 2, width: bounds.width, height: thickness)
            fill.frame = CGRect(x: 0, y: track.frame.minY, width: bounds.width * min(1, max(0, progress)), height: thickness)
            track.cornerRadius = thickness / 2; fill.cornerRadius = thickness / 2
            CATransaction.commit()
        }
        @objc private func handle(_ gesture: OwnedTouch) {
            let fraction = Double(min(1, max(0, gesture.point.x / max(1, bounds.width))))
            switch gesture.state {
            case .began: if available { began(fraction) }
            case .changed: if available { moved(fraction) }
            case .ended:
                if available { moved(fraction) }
                ended(false)
            case .cancelled, .failed: ended(true)
            default: break
            }
            setNeedsLayout()
        }
        override func accessibilityIncrement() { adjust(0.05) }
        override func accessibilityDecrement() { adjust(-0.05) }
        private func adjust(_ delta: Double) { guard available else { return }; began(progress); moved(min(1, max(0, progress + delta))); ended(false) }
    }
    private final class OwnedTouch: UIGestureRecognizer {
        var point = CGPoint.zero
        private weak var trackedTouch: UITouch?
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            guard trackedTouch == nil else {
                for extra in touches { ignore(extra, for: event) }
                return
            }
            guard touches.count == 1, let touch = touches.first else { state = .failed; return }
            // Leave the system's screen-edge back gesture available in chat
            // and recording navigation, even if its touch overlaps this track.
            if let window = view?.window, touch.location(in: window).x < 24 { state = .failed; return }
            trackedTouch = touch; point = touch.location(in: view); state = .began
        }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let touch = trackedTouch, touches.contains(touch) else { return }
            point = touch.location(in: view); state = .changed
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let touch = trackedTouch, touches.contains(touch) else { return }
            point = touch.location(in: view); state = .ended
        }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .cancelled }
        override func reset() { trackedTouch = nil; point = .zero }
        override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { true }
        override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    }
}

/// One long-press recognizer owns a hold only after its delay. It deliberately
/// does not conform to ReelTouchOwningView: quick drags must still reach date
/// paging and the vertical feed before a hold has actually been recognized.
struct ReelHoldSurface: UIViewRepresentable {
    var began: (Bool) -> Void
    var ended: (Bool) -> Void
    var tapped: () -> Void = {}
    func makeUIView(context: Context) -> Surface { Surface() }
    func updateUIView(_ view: Surface, context: Context) { view.began = began; view.ended = ended; view.tapped = tapped }
    static func dismantleUIView(_ view: Surface, coordinator: ()) { view.finishHold() }
    final class Surface: UIView, UIGestureRecognizerDelegate {
        var began: (Bool) -> Void = { _ in }
        var ended: (Bool) -> Void = { _ in }
        var tapped: () -> Void = {}
        private var sideHold: Bool?
        override init(frame: CGRect) {
            super.init(frame: frame)
            let recognizer = UILongPressGestureRecognizer(target: self, action: #selector(handle(_:)))
            recognizer.minimumPressDuration = 0.2; recognizer.allowableMovement = 12
            recognizer.delegate = self
            addGestureRecognizer(recognizer)
            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
            tap.delegate = self
            tap.require(toFail: recognizer)
            tap.cancelsTouchesInView = false
            addGestureRecognizer(tap)
            isAccessibilityElement = false
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            // Leave the header, native action buttons, and progress acquisition
            // region independent of the video-body hold recognizer.
            point.y >= 0 && point.y < bounds.height - 38 && super.point(inside: point, with: event)
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let window else { return true }
            return touch.location(in: window).x >= 24
        }
        @objc private func handle(_ recognizer: UILongPressGestureRecognizer) {
            switch recognizer.state {
            case .began:
                let fraction = recognizer.location(in: self).x / max(1, bounds.width)
                let side = fraction <= 0.28 || fraction >= 0.72
                sideHold = side; began(side)
            case .ended, .cancelled, .failed: finishHold()
            default: break
            }
        }
        @objc private func handleTap() { tapped() }
        func finishHold() { if let sideHold { self.sideHold = nil; ended(sideHold) } }
    }
}
