import SwiftUI
import UIKit

/// UIKit lets a normal scroll win before the hold duration expires. The
/// continuous long press owns movement only after an intentional portrait lift.
struct TribePortraitDragGesture: UIGestureRecognizerRepresentable {
    var began: (CGPoint) -> Void
    var moved: (CGPoint) -> Void
    var ended: (Bool) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }
    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let hold = UILongPressGestureRecognizer()
        hold.minimumPressDuration = 0.32
        hold.allowableMovement = 14
        hold.numberOfTouchesRequired = 1
        hold.cancelsTouchesInView = true
        return hold
    }
    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began:
            context.coordinator.lifted = true
            began(recognizer.location(in: nil))
        case .changed:
            if context.coordinator.lifted { moved(recognizer.location(in: nil)) }
        case .ended, .cancelled, .failed:
            guard context.coordinator.lifted else { return }
            context.coordinator.lifted = false
            ended(recognizer.state == .ended)
        default: break
        }
    }
    final class Coordinator { var lifted = false }
}
