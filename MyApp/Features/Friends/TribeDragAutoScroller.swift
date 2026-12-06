import SwiftUI
import UIKit

/// Scroll the actual list while the lifted portrait remains under its finger.
/// A display link avoids jumping whole sections or moving the drag preview.
struct TribeDragAutoScroller: UIViewRepresentable {
    var location: CGPoint?

    func makeUIView(context: Context) -> Marker { Marker() }
    func updateUIView(_ view: Marker, context: Context) { view.location = location }
    static func dismantleUIView(_ view: Marker, coordinator: ()) { view.stop() }

    final class Marker: UIView {
        var location: CGPoint? {
            didSet {
                if location == nil { stop() }
                else if displayLink == nil {
                    let link = CADisplayLink(target: self, selector: #selector(tick))
                    link.add(to: .main, forMode: .common); displayLink = link
                }
            }
        }
        private var displayLink: CADisplayLink?
        func stop() { displayLink?.invalidate(); displayLink = nil }
        @objc private func tick() {
            guard let location, let scroll = scrollAncestor(), let window else { return }
            let frame = scroll.convert(scroll.bounds, to: window)
            let touch = window.convert(location, from: nil)
            let edge: CGFloat = 84
            var velocity: CGFloat = 0
            if touch.y < frame.minY + edge { velocity = -min(12, max(0, (frame.minY + edge - touch.y) / 6)) }
            else if touch.y > frame.maxY - edge { velocity = min(12, max(0, (touch.y - frame.maxY + edge) / 6)) }
            guard velocity != 0 else { return }
            let minimum = -scroll.adjustedContentInset.top
            let maximum = max(minimum, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
            let next = min(maximum, max(minimum, scroll.contentOffset.y + velocity))
            if abs(next - scroll.contentOffset.y) > 0.1 { scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: next), animated: false) }
        }
        private func scrollAncestor() -> UIScrollView? {
            var view = superview
            while let current = view {
                if let scroll = current as? UIScrollView { return scroll }
                view = current.superview
            }
            return nil
        }
    }
}
