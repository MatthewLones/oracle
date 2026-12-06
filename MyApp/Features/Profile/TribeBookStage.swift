import SwiftUI

@MainActor struct TribeBookStage<Content: View>: View {
    let person: TribeBookPerson
    var hapticsEnabled = true
    @ViewBuilder var content: () -> Content
    @StateObject private var motion = TribeBookMotion()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var loaded = false
    @State private var appeared = false
    @State private var loadError: String?
    @State private var needsRenderer = true
    @State private var pendingClose = false
    @State private var orbitStart: TribeBookPose?
    @State private var dragStart: CGFloat?
    private var backdrop: UIColor { .systemBackground }

    var body: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width)
            let p = motion.pose.progress
            let panel = motion.pose.drawerProgress
            ZStack {
                Color(uiColor: backdrop)
                if needsRenderer && appeared && scenePhase == .active {
                    TribeBookRenderer(person: person, pose: motion.pose, background: backdrop, onLoad: { result in
                        switch result {
                        case .success:
                            loaded = true; loadError = nil
                            if pendingClose { pendingClose = false; motion.settle(open: false, reducedMotion: reduceMotion) }
                        case .failure(let error): loadError = error.localizedDescription
                        }
                    })
                    .opacity(motion.pose.bookOpacity).accessibilityHidden(true)
                }
                if p == 0 {
                    Color.clear.contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 10).onChanged { value in
                            guard loaded, !reduceMotion else { return }
                            if orbitStart == nil { orbitStart = motion.pose }
                            if let start = orbitStart {
                                motion.orbit(yaw: start.yaw + Float(value.translation.width)*0.012,
                                             pitch: start.pitch + Float(value.translation.height)*0.009)
                            }
                        }.onEnded { _ in orbitStart = nil })
                        .onTapGesture { open() }
                        .accessibilityElement().accessibilityLabel("Open \(person.name)'s book")
                        .accessibilityAddTraits(.isButton).accessibilityValue(loaded ? "Ready" : "Loading")
                        .accessibilityIdentifier("profile-book").accessibilityAction { open() }
                    VStack(alignment: .leading) {
                        Spacer()
                        if let loadError {
                            Text(loadError).font(.caption).foregroundStyle(.secondary)
                            Button("Read profile") { motion.settle(open: true, reducedMotion: true) }
                        } else if !loaded { ProgressView("Preparing your edition…") }
                        else { Text("Drag to explore · Tap to open").font(.caption).foregroundStyle(.secondary) }
                    }.padding(.horizontal, 26).padding(.bottom, 24).frame(maxWidth: .infinity, alignment: .leading)
                        .allowsHitTesting(loadError != nil)
                }
                VStack(spacing: 0) {
                    HStack {
                        Button { close() } label: { Label("Close book", systemImage: "chevron.left").font(.system(size: 15, weight: .medium)) }
                            .accessibilityIdentifier("book.close")
                        Spacer()
                    }.padding(.horizontal, 22).padding(.vertical, 14)
                    content().frame(maxWidth: .infinity, maxHeight: .infinity)
                }.frame(width: width, height: geometry.size.height)
                    .background(JournalStyle.background)
                    .clipShape(RoundedRectangle(cornerRadius: 28*(1-panel)))
                    .shadow(color: .black.opacity(p > 0.001 && p < 0.999 ? 0.15 : 0), radius: 24, x: -8)
                    .overlay(alignment: .leading) {
                        Color.clear.frame(width: 24).contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance: 8).onChanged { value in
                                if dragStart == nil { dragStart = motion.pose.progress; needsRenderer = true; motion.stop() }
                                motion.scrub((dragStart ?? 1)-max(0, value.translation.width/width))
                            }.onEnded { value in
                                let dismiss = value.predictedEndTranslation.width/width > 0.30 || motion.pose.drawerProgress < 0.60
                                dragStart = nil
                                motion.settle(open: !dismiss, reducedMotion: reduceMotion)
                            })
                    }
                    .offset(x: width*(1-panel))
                    .allowsHitTesting(p > 0.96 || dragStart != nil)
                    .accessibilityHidden(p < 0.98)
            }.clipped()
                .onChange(of: motion.pose.progress) { _, value in
                    if value == 1 && dragStart == nil { needsRenderer = false; loaded = false }
                }
        }
        .onAppear { appeared = true; motion.hapticsEnabled = hapticsEnabled }
        .onChange(of: person.cacheKey) { _, _ in loaded = false; loadError = nil }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { motion.scrub(motion.pose.progress >= 0.5 ? 1 : 0) }
        }
        .onDisappear { appeared = false; motion.stop() }
    }
    private func open() {
        guard loaded, !motion.isAnimating else { return }
        motion.settle(open: true, reducedMotion: reduceMotion)
    }
    private func close() {
        if reduceMotion { needsRenderer = true; motion.settle(open: false, reducedMotion: true); return }
        pendingClose = true; loaded = false; needsRenderer = true
    }
}
