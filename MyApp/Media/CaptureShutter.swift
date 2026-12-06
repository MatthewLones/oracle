import SwiftUI
import UIKit

/// The recognizer acquires the shutter touch immediately. A UIControl's tracking
/// alone can be cancelled by the sheet's pan once a held finger leaves its bounds.
struct CaptureShutter: UIViewRepresentable {
    enum Style: Equatable { case photo, video, audio }
    let style: Style
    let recording: Bool
    let enabled: Bool
    let identifier: String
    let label: String
    let tap: () -> Void
    let holdBegan: () -> Void
    let holdEnded: () -> Void
    var holdMoved: (CGFloat) -> Void = { _ in }
    var holdDragged: (CGSize) -> Void = { _ in }
    var touchChanged: (Bool) -> Void = { _ in }
    var holdCancelled: (() -> Void)? = nil
    var interactionActive = true
    var allowsRecordingHold = false
    @Environment(\.colorScheme) private var colorScheme

    func makeUIView(context: Context) -> ShutterControl { ShutterControl() }
    func updateUIView(_ view: ShutterControl, context: Context) {
        view.style = style
        view.recording = recording
        view.allowsRecordingHold = allowsRecordingHold
        view.admitsTouches = enabled && interactionActive
        view.ink = style == .audio ? (colorScheme == .dark ? .white : .black) : .white
        view.accessibilityIdentifier = identifier
        view.accessibilityLabel = label
        view.accessibilityTraits = enabled ? [.button] : [.button, .notEnabled]
        view.tap = tap
        view.holdBegan = holdBegan
        view.holdEnded = holdEnded
        view.holdMoved = holdMoved
        view.holdDragged = holdDragged
        view.touchChanged = touchChanged
        view.holdCancelled = holdCancelled
        // Recording presentation updates keep the acquired gesture. Leaving the
        // active scene explicitly cancels its timer and touch ownership as well.
        if !interactionActive { view.cancelTouch() }
        view.isEnabled = view.admitsTouches || view.ownsTouch
        view.setNeedsDisplay()
    }
    static func dismantleUIView(_ view: ShutterControl, coordinator: ()) { view.cancelTouch() }

    final class ShutterControl: UIControl {
        var style: Style = .video
        var recording = false
        var allowsRecordingHold = false
        var admitsTouches = true
        var ink = UIColor.white
        var tap: (() -> Void)?
        var holdBegan: (() -> Void)?
        var holdEnded: (() -> Void)?
        var holdMoved: ((CGFloat) -> Void)?
        var holdDragged: ((CGSize) -> Void)?
        var touchChanged: ((Bool) -> Void)?
        var holdCancelled: (() -> Void)?
        private var start = CGPoint.zero
        private var current = CGPoint.zero
        private var pendingHold: DispatchWorkItem?
        private var holding = false
        private var beganRecording = false
        private(set) var ownsTouch = false
        private lazy var ownership = ShutterTouchRecognizer(target: self, action: #selector(track(_:)))

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            isAccessibilityElement = true
            accessibilityTraits = .button
            isMultipleTouchEnabled = false
            ownership.admitsTouch = { [weak self] in self?.admitsTouches == true }
            addGestureRecognizer(ownership)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override var intrinsicContentSize: CGSize { CGSize(width: 112, height: 112) }
        override func draw(_ rect: CGRect) {
            let center = CGPoint(x: bounds.midX, y: bounds.midY)
            let ring = UIBezierPath(ovalIn: CGRect(x: center.x - 39, y: center.y - 39, width: 78, height: 78))
            ink.setStroke(); ring.lineWidth = 4; ring.stroke()
            let fill = style == .video || (style == .photo && recording) ? UIColor.systemRed : ink
            fill.setFill()
            if recording {
                UIBezierPath(roundedRect: CGRect(x: center.x - 16, y: center.y - 16, width: 32, height: 32), cornerRadius: 6).fill()
            } else {
                UIBezierPath(ovalIn: CGRect(x: center.x - 32, y: center.y - 32, width: 64, height: 64)).fill()
            }
        }
        @objc private func track(_ recognizer: ShutterTouchRecognizer) {
            switch recognizer.state {
            case .began: begin(at: recognizer.point)
            case .changed: move(to: recognizer.point)
            case .ended:
                let inside = bounds.insetBy(dx: -30, dy: -30).contains(convert(recognizer.point, from: nil))
                finish(inside: inside, cancelled: false)
            case .cancelled, .failed: cancelTouch()
            default: break
            }
        }
        // Internal entry points also let deterministic regression tests exercise
        // the same timer/lifecycle path without fabricating UITouch instances.
        func begin(at point: CGPoint) {
            guard admitsTouches, !ownsTouch else { return }
            ownsTouch = true
            start = point; current = point
            beganRecording = recording
            holding = false
            touchChanged?(true)
            UIView.animate(withDuration: 0.1, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
            }
            guard !recording || allowsRecordingHold else { return }
            let pending = DispatchWorkItem { [weak self] in self?.beginHold() }
            pendingHold = pending
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: pending)
        }
        func beginHold() {
            guard ownsTouch, (!beganRecording || allowsRecordingHold), !holding else { return }
            pendingHold?.cancel(); pendingHold = nil
            holding = true
            holdBegan?()
            reportMovement()
        }
        func move(to point: CGPoint) {
            guard ownsTouch else { return }
            current = point
            if holding { reportMovement() }
        }
        private func reportMovement() {
            holdMoved?(start.y - current.y)
            holdDragged?(CGSize(width: current.x - start.x, height: start.y - current.y))
        }
        func finish(inside: Bool, cancelled: Bool) {
            guard ownsTouch else { return }
            pendingHold?.cancel(); pendingHold = nil
            let wasHolding = holding
            holding = false; ownsTouch = false
            touchChanged?(false)
            resetPress()
            if wasHolding {
                if cancelled, let holdCancelled { holdCancelled() }
                else { holdEnded?() }
            } else if !cancelled, inside || beganRecording { tap?() }
            isEnabled = admitsTouches
        }
        func cancelTouch() { finish(inside: false, cancelled: true) }
        private func resetPress() {
            UIView.animate(withDuration: 0.12, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) { self.transform = .identity }
        }
        override func accessibilityActivate() -> Bool {
            guard admitsTouches else { return false }
            tap?()
            return true
        }
    }
}

/// A continuous, single-touch recognizer; it never tests the moved point against
/// the original hit region and ends only on lift, cancellation or view removal.
final class ShutterTouchRecognizer: UIGestureRecognizer {
    var admitsTouch: () -> Bool = { true }
    private var trackedTouch: UITouch?
    private(set) var point = CGPoint.zero
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard trackedTouch == nil else {
            touches.forEach { ignore($0, for: event) }
            return
        }
        guard admitsTouch(), let touch = touches.first else { state = .failed; return }
        trackedTouch = touch
        point = touch.location(in: nil)
        state = .began
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let trackedTouch, touches.contains(trackedTouch) else { return }
        point = trackedTouch.location(in: nil)
        state = .changed
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let trackedTouch, touches.contains(trackedTouch) else { return }
        point = trackedTouch.location(in: nil)
        state = .ended
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .cancelled }
    override func reset() { trackedTouch = nil; super.reset() }
}

/// Each hold owns an identity across microphone permission and capture-queue
/// awaits. Releasing/cancelling invalidates it before another hold can begin.
struct CaptureHoldSession {
    private var token = UUID()
    private(set) var holding = false
    private(set) var locked = false
    private(set) var preparing = false

    mutating func begin(preparing: Bool) -> UUID {
        token = UUID(); holding = true; locked = false; self.preparing = preparing
        return token
    }
    mutating func lock() { if holding { locked = true } }
    mutating func unlock() { locked = false }
    /// Returns whether the unlocked recording should stop.
    mutating func release() -> Bool {
        holding = false
        if locked { return false }
        cancel(); return true
    }
    mutating func cancel() {
        token = UUID(); holding = false; locked = false; preparing = false
    }
    @discardableResult
    mutating func finishPreparing(token expected: UUID) -> Bool {
        guard token == expected else { return false }
        preparing = false; return true
    }
}
