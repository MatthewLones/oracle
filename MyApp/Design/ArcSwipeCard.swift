import SwiftUI
import UIKit

/// Horizontal intent owns the card; vertical gestures stay with its scroll view.
struct ArcSwipeCard<Content: View>: View {
    var leftSymbol = "trash"
    var rightSymbol = "trash"
    var leftLabel = "Reject question"
    var rightLabel = "Reject question"
    var rightEnabled = true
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
                hint(rightSymbol).opacity(offset > 14 && rightEnabled ? cueOpacity : 0)
                Spacer()
                hint(leftSymbol).opacity(offset < -14 ? cueOpacity : 0)
            }.padding(22).accessibilityHidden(true)
            content()
                .rotation3DEffect(.degrees(reduceMotion ? 0 : Double(offset / width) * 3), axis: (x: 0, y: 1, z: 0), perspective: 0.2)
                .rotationEffect(.degrees(reduceMotion ? 0 : Double(offset / width) * 5), anchor: .bottom)
                .offset(x: offset, y: reduceMotion ? 0 : -min(14, pow(abs(offset) / width, 2) * 10))
                .gesture(HorizontalPanGesture(enabled: !finishing, arbitratesVerticalScroll: true, changed: { value, _ in
                    offset = !rightEnabled && value.width > 0 ? value.width * 0.12 : value.width
                    if let band = feedback.update(distance: offset, threshold: min(100, width * 0.28), allowed: rightEnabled || offset < 0), store.state.hapticsEnabled {
                        UIImpactFeedbackGenerator(style: band < 4 ? .soft : .medium).impactOccurred(intensity: band < 4 ? 0.4 : 0.65)
                    }
                }, ended: finish))
        }.onGeometryChange(for: CGFloat.self) { max(1, $0.size.width) } action: { width = $0 }
            .accessibilityAction(named: Text(leftLabel)) { _ = onSwipe(false) }
            .accessibilityActions { if rightEnabled { Button(rightLabel) { _ = onSwipe(true) } } }
    }
    private var cueOpacity: Double { min(1, max(0, abs(Double(offset)) - 14) / 65) }
    private func hint(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 19, weight: .medium))
            .foregroundStyle(DiscoveryStyle.forest).frame(width: 46, height: 46)
            .background(JournalStyle.field, in: Circle())
    }
    private func finish(_ translation: CGSize, _ velocity: CGSize, _ cancelled: Bool) {
        let projected = translation.width + velocity.width * 0.13
        let commit = !cancelled && (rightEnabled || translation.width < 0) && abs(translation.width) > 35 && projected * translation.width > 0
            && (abs(translation.width) > min(100, width * 0.28) || abs(projected) > width * 0.45)
        feedback.reset()
        guard commit else {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.18)) { offset = 0 }
            return
        }
        finishing = true
        let right = translation.width > 0
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { offset = (right ? 1 : -1) * (width + 40) } completion: {
            if !onSwipe(right) {
                withAnimation(.spring(duration: 0.3)) { offset = 0 }
                finishing = false
            }
        }
    }
}
