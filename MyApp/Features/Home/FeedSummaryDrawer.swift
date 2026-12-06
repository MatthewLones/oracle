import SwiftUI
import UIKit

enum FeedSummaryMode { case collapsed, preview, expanded }

enum FeedSummaryLayout {
    static let collapsedHeight: CGFloat = 48
    static func previewLimit(available: CGFloat) -> CGFloat {
        let safe = max(collapsedHeight, available.isFinite ? available : 400)
        return min(safe, max(min(110, safe), min(280, safe * 0.48)))
    }
    static func previewHeight(_ requested: Double, available: CGFloat) -> CGFloat {
        let safe = requested.isFinite ? CGFloat(requested) : 150
        return min(max(min(110, max(collapsedHeight, available)), safe), previewLimit(available: available))
    }
    static func height(mode: FeedSummaryMode, preview: Double, available: CGFloat) -> CGFloat {
        switch mode {
        case .collapsed: collapsedHeight
        case .preview: previewHeight(preview, available: available)
        case .expanded: min(max(collapsedHeight, available), max(160, min(available - 70, available * 0.78)))
        }
    }
}

struct FeedSummaryDrawer: View {
    let postID: String
    let bullets: [SummaryBullet]
    @Binding var mode: FeedSummaryMode
    @Binding var previewHeight: Double
    let availableHeight: CGFloat
    var canSeek = true
    let onReference: (SourceReference) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var initialHeight: CGFloat = 150
    @State private var resizeOriginMode = FeedSummaryMode.preview
    @State private var originalPreviewHeight = 150.0
    private var height: CGFloat { FeedSummaryLayout.height(mode: mode, preview: previewHeight, available: availableHeight) }

    var body: some View {
        VStack(spacing: 0) {
            FeedSummaryResizeHandle(value: height, maximum: FeedSummaryLayout.previewLimit(available: availableHeight),
                began: {
                    initialHeight = height
                    resizeOriginMode = mode
                    originalPreviewHeight = previewHeight
                }, moved: { translation in
                    previewHeight = Double(FeedSummaryLayout.previewHeight(Double(initialHeight - translation), available: availableHeight))
                    mode = .preview
                }, ended: { translation, cancelled in
                    if cancelled { mode = resizeOriginMode; previewHeight = originalPreviewHeight; return }
                    if abs(translation) < 6 { animate { mode = mode == .expanded ? .collapsed : .expanded } }
                    else if initialHeight - translation < 85 { animate { mode = .collapsed } }
                    else if initialHeight - translation > FeedSummaryLayout.previewLimit(available: availableHeight) + 45 {
                        animate { mode = .expanded }
                    }
                }, adjusted: { delta in
                    previewHeight = Double(FeedSummaryLayout.previewHeight(previewHeight + Double(delta), available: availableHeight))
                    mode = .preview
                }, activated: { animate { mode = mode == .expanded ? .collapsed : .expanded } })
                .frame(height: 20)

            if mode == .collapsed {
                Button { animate { mode = .expanded } } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "text.alignleft")
                        Text("Highlights").fontWeight(.semibold)
                        if !bullets.isEmpty { Text("· \(bullets.count) moments").foregroundStyle(.secondary) }
                        Spacer()
                        Image(systemName: "chevron.up").font(.caption2.weight(.semibold))
                    }.font(.caption).padding(.horizontal, 17).frame(height: 28)
                }.buttonStyle(.plain).accessibilityLabel("Expand video highlights")
                    .accessibilityIdentifier("summary.expand.\(postID)")
            } else {
                HStack {
                    Button { animate { mode = .expanded } } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "text.alignleft").font(.caption)
                            Text("Highlights").font(.system(size: 13, weight: .semibold))
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.buttonStyle(.plain).accessibilityLabel("Expand video highlights")
                        .accessibilityIdentifier("summary.expand.\(postID)")
                    Button { animate { mode = .collapsed } } label: {
                        Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                            .frame(width: 34, height: 30)
                    }.buttonStyle(.plain).accessibilityLabel("Collapse video highlights")
                        .accessibilityIdentifier("summary.collapse.\(postID)")
                }.padding(.leading, 17).padding(.trailing, 8).frame(height: 32)

                if mode == .preview {
                    Button { animate { mode = .expanded } } label: {
                        VStack(alignment: .leading, spacing: 9) {
                            if bullets.isEmpty { unavailable }
                            else {
                                ForEach(bullets.prefix(2)) { bullet in
                                    HStack(alignment: .top, spacing: 8) {
                                        Text("•").foregroundStyle(.secondary)
                                        Text(bullet.text).font(.system(size: 13)).lineSpacing(3)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                            }
                        }.padding(.horizontal, 17).padding(.bottom, 14)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).clipped()
                    }.buttonStyle(.plain).accessibilityLabel(bullets.isEmpty ? "No summary yet. Expand highlights" : "Read all highlights")
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            if bullets.isEmpty { unavailable }
                            else {
                                Text("Tap a time to watch that moment.").font(.caption).foregroundStyle(.secondary)
                                ForEach(bullets) { bullet in
                                    HStack(alignment: .top, spacing: 9) {
                                        Circle().fill(Color.primary.opacity(0.4)).frame(width: 4, height: 4).padding(.top, 7)
                                        VStack(alignment: .leading, spacing: 7) {
                                            Text(bullet.text).font(.system(size: 14)).lineSpacing(4)
                                                .fixedSize(horizontal: false, vertical: true)
                                            Button { onReference(bullet.reference) } label: {
                                                Label(ReelPlayback.time(bullet.reference.seconds), systemImage: "arrow.up.right")
                                                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                                    .padding(.horizontal, 9).padding(.vertical, 6)
                                                    .background(Color.primary.opacity(0.06), in: Capsule())
                                            }.buttonStyle(.plain).disabled(!canSeek)
                                                .accessibilityLabel("Watch from \(ReelPlayback.time(bullet.reference.seconds)): \(bullet.text)")
                                                .accessibilityIdentifier("summary.citation.\(bullet.id)")
                                        }.frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                            }
                        }.padding(.horizontal, 17).padding(.top, 3).padding(.bottom, 20)
                    }.scrollIndicators(.hidden).accessibilityIdentifier("summary.text.\(postID)")
                }
            }
        }
        .frame(height: height, alignment: .top).frame(maxWidth: .infinity)
        .background(.regularMaterial, in: UnevenRoundedRectangle(topLeadingRadius: 20, topTrailingRadius: 20))
        .overlay(alignment: .top) { Rectangle().fill(Color.primary.opacity(0.06)).frame(height: 0.5).padding(.horizontal, 20) }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 20, topTrailingRadius: 20))
        .accessibilityElement(children: .contain).accessibilityIdentifier("summary.drawer.\(postID)")
    }

    private var unavailable: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("No summary yet").font(.system(size: 13, weight: .medium))
            Text("You can still watch and scrub the original recording.").font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func animate(_ change: () -> Void) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.88), change)
    }
}

/// This narrow handle owns only its acquired touch. Video-body drags still
/// belong to date paging / Home, and expanded text has its own native scroll.
private struct FeedSummaryResizeHandle: UIViewRepresentable {
    var value: CGFloat
    var maximum: CGFloat
    var began: () -> Void
    var moved: (CGFloat) -> Void
    var ended: (CGFloat, Bool) -> Void
    var adjusted: (CGFloat) -> Void
    var activated: () -> Void
    func makeUIView(context: Context) -> Handle { Handle() }
    func updateUIView(_ view: Handle, context: Context) {
        view.began = began; view.moved = moved; view.ended = ended; view.adjusted = adjusted; view.activated = activated
        view.accessibilityValue = "\(Int(value)) points"
    }
    static func dismantleUIView(_ view: Handle, coordinator: ()) { view.cancel() }
    final class Handle: UIView, ReelTouchOwningView {
        var began: () -> Void = {}
        var moved: (CGFloat) -> Void = { _ in }
        var ended: (CGFloat, Bool) -> Void = { _, _ in }
        var adjusted: (CGFloat) -> Void = { _ in }
        var activated: () -> Void = {}
        private let capsule = UIView()
        private var origin: CGFloat?
        private var translation: CGFloat = 0
        override init(frame: CGRect) {
            super.init(frame: frame)
            isAccessibilityElement = true; accessibilityLabel = "Highlights height"
            accessibilityTraits = [.adjustable, .button]
            capsule.backgroundColor = .tertiaryLabel; capsule.layer.cornerRadius = 2
            addSubview(capsule)
            addGestureRecognizer(OwnedTouch(target: self, action: #selector(touch(_:))))
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override func layoutSubviews() {
            super.layoutSubviews(); capsule.frame = CGRect(x: (bounds.width - 32) / 2, y: 8, width: 32, height: 4)
        }
        @objc private func touch(_ gesture: OwnedTouch) {
            switch gesture.state {
            case .began: origin = gesture.y; translation = 0; began()
            case .changed:
                guard let origin else { return }; translation = gesture.y - origin; moved(translation)
            case .ended:
                guard let origin else { return }; translation = gesture.y - origin
                self.origin = nil; ended(translation, false)
            case .failed, .cancelled: cancel()
            default: break
            }
        }
        func cancel() { if origin != nil { origin = nil; ended(translation, true) } }
        override func accessibilityIncrement() { adjusted(24) }
        override func accessibilityDecrement() { adjusted(-24) }
        override func accessibilityActivate() -> Bool { activated(); return true }
    }
    private final class OwnedTouch: UIGestureRecognizer {
        var y: CGFloat = 0
        private weak var first: UITouch?
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            guard first == nil, let touch = touches.first else { state = .failed; return }
            first = touch; y = touch.location(in: nil).y; state = .began
        }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let first, touches.contains(first) else { return }; y = first.location(in: nil).y; state = .changed
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let first, touches.contains(first) else { return }; y = first.location(in: nil).y; state = .ended
        }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .cancelled }
        override func reset() { first = nil; y = 0 }
        override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { true }
        override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    }
}
