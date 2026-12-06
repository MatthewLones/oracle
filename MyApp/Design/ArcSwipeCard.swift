import SwiftUI
import UIKit

/// Horizontal intent owns the card; vertical gestures stay with its scroll view.
struct ArcSwipeCard<Content: View>: View {
    var leftSymbol = "trash"
    var rightSymbol = "trash"
    var leftLabel = "Reject question"
    var rightLabel = "Reject question"
    let onSwipe: (Bool) -> Bool
    @ViewBuilder var content: () -> Content
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset: CGFloat = 0
    @State private var width: CGFloat = 320
    @State private var finishing = false
    @State private var feedback = DiscoverySwipeFeedback()

    var body: some View {
        ZStack {
            HStack {
                hint(rightSymbol)
                Spacer()
                hint(leftSymbol)
            }.padding(22).opacity(min(1, abs(Double(offset)) / 75)).accessibilityHidden(true)
            content()
                .rotation3DEffect(.degrees(reduceMotion ? 0 : Double(offset / width) * 9), axis: (x: 0, y: 1, z: 0), perspective: 0.35)
                .rotationEffect(.degrees(reduceMotion ? 0 : Double(offset / width) * 17), anchor: .bottom)
                .offset(x: offset, y: reduceMotion ? 0 : -min(90, pow(abs(offset) / width, 2) * 65))
                .gesture(HorizontalPanGesture(enabled: !finishing, arbitratesVerticalScroll: true, changed: { value, _ in
                    offset = value.width
                    if let band = feedback.update(distance: offset, threshold: min(100, width * 0.28), allowed: true), store.state.hapticsEnabled {
                        UIImpactFeedbackGenerator(style: band < 4 ? .soft : .medium).impactOccurred(intensity: band < 4 ? 0.4 : 0.65)
                    }
                }, ended: finish))
        }.onGeometryChange(for: CGFloat.self) { max(1, $0.size.width) } action: { width = $0 }
            .accessibilityAction(named: Text(leftLabel)) { _ = onSwipe(false) }
            .accessibilityAction(named: Text(rightLabel)) { _ = onSwipe(true) }
    }
    private func hint(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 19, weight: .medium))
            .foregroundStyle(DiscoveryStyle.forest).frame(width: 46, height: 46)
            .background(JournalStyle.field, in: Circle())
    }
    private func finish(_ translation: CGSize, _ velocity: CGSize, _ cancelled: Bool) {
        let projected = translation.width + velocity.width * 0.13
        let commit = !cancelled && abs(translation.width) > 24 && projected * translation.width > 0
            && (abs(translation.width) > min(100, width * 0.28) || abs(projected) > width * 0.45)
        feedback.reset()
        guard commit else {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.18)) { offset = 0 }
            return
        }
        finishing = true
        let right = translation.width > 0
        withAnimation(reduceMotion ? nil : .easeIn(duration: 0.22)) { offset = (right ? 1 : -1) * (width + 160) } completion: {
            if !onSwipe(right) {
                withAnimation(.spring(duration: 0.3)) { offset = 0 }
                finishing = false
            }
        }
    }
}
