import SwiftUI

struct DiscoveryPromptOrb: View {
    let model: DiscoveryModel
    let openText: () -> Void
    let openResults: () -> Void
    var active = true
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var voice = OracleVoiceInput()
    @State private var visible = false

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 20) {
                Spacer(minLength: 8)
                let diameter = max(140, min(250, geometry.size.width - 100))
                ZStack {
                    Button(action: toggleVoice) {
                        OracleVoiceOrb(activity: voice.audio.level, active: visible, recording: voice.isBusy, discovery: true)
                            .frame(width: diameter, height: diameter).contentShape(Circle())
                    }.buttonStyle(.plain).disabled(!active || voice.isPreparing || voice.isTranscribing)
                        .accessibilityLabel(voice.audio.isRecording ? "Send spoken search" : "Record a search")
                        .accessibilityValue(voice.audio.isRecording ? "Recording" : "Idle")
                        .accessibilityIdentifier("discovery.orb")
                    HStack {
                        Spacer()
                        OracleRoundButton(symbol: "bubble.left", label: "Type a search") {
                            OracleFeedback.play(.tap, haptics: store.state.hapticsEnabled); model.prompt = ""; openText()
                        }.disabled(voice.isBusy).accessibilityIdentifier("discovery.orb.chat")
                    }.frame(width: min(350, geometry.size.width - 32))
                        .offset(y: -diameter * 0.43 - (voice.isBusy ? 34 : 0))
                        .animation(.spring(duration: 0.28), value: voice.isBusy)
                }.frame(height: diameter + 86)
                if voice.audio.isRecording {
                    HStack(spacing: 7) {
                        Circle().fill(.red).frame(width: 6, height: 6)
                        Text(RecordingDuration.label(voice.audio.duration)).font(.system(size: 12, design: .monospaced))
                    }.frame(height: 20)
                } else if voice.isBusy { ProgressView().frame(height: 20) }
                else { Text("Find someone").font(JournalStyle.heading(29)).tracking(-0.5) }
                if let error = voice.error { Text(error).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 28) }
                Spacer(minLength: 20)
            }.frame(maxWidth: .infinity, minHeight: geometry.size.height)
        }.accessibilityElement(children: .contain).accessibilityIdentifier("discovery.prompt-page")
            .onAppear { visible = active }
            .onChange(of: active) { _, active in
                visible = active
                if !active { voice.cancel(); store.oracleFocused = false }
            }
            .onDisappear { visible = false; voice.cancel(); store.oracleFocused = false }
            .onChange(of: voice.isBusy) { _, busy in store.oracleFocused = visible && busy }
            .onChange(of: scenePhase) { _, phase in if phase == .background { voice.cancel() } }
    }
    private func toggleVoice() {
        OracleFeedback.play(.tap, haptics: store.state.hapticsEnabled)
        if voice.audio.isRecording {
            Task {
                guard let transcript = await voice.finish() else { return }
                model.oracleTranscript = transcript; model.prompt = transcript
                model.reviewOracleQuery()
                if model.submitOracleQuery() { openResults() }
            }
        } else { Task { await voice.begin() } }
    }
}

struct DiscoveryTextPromptSheet: View {
    let model: DiscoveryModel
    let send: () -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    var body: some View {
        @Bindable var model = model
        NavigationStack {
            VStack(alignment: .leading, spacing: 22) {
                Text("Find someone").font(JournalStyle.heading(33)).tracking(-0.7)
                TextField("I'd love to meet someone who…", text: $model.prompt, axis: .vertical)
                    .font(.system(size: 18)).lineSpacing(5).lineLimit(5...10).focused($focused)
                    .padding(20).background(JournalStyle.field, in: RoundedRectangle(cornerRadius: 24))
                    .accessibilityIdentifier("discovery.prompt")
                Spacer(minLength: 0)
            }.padding(24).background(JournalStyle.background)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close search") }
                    ToolbarItem(placement: .confirmationAction) {
                        Button { focused = false; send() } label: { Image(systemName: "arrow.up") }
                            .accessibilityLabel("Find people").accessibilityIdentifier("oracle.submit")
                            .disabled(model.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }.onAppear { focused = true }
        }
    }
}

struct DiscoverySearchAnimation: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var start = Date()
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || scenePhase != .active)) { timeline in
            let time = reduceMotion ? 0 : timeline.date.timeIntervalSince(start)
            ZStack {
                ForEach(0..<5) { index in
                    let angle = Double(index) * .pi * 0.4 + time * 1.4
                    RoundedRectangle(cornerRadius: 16)
                        .fill(JournalStyle.background)
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(DiscoveryStyle.forest.opacity(0.14), lineWidth: 0.7))
                        .shadow(color: DiscoveryStyle.forest.opacity(0.07), radius: 16, y: 7)
                        .frame(width: 62, height: 83)
                        .rotation3DEffect(.degrees(sin(angle) * 35), axis: (x: 0, y: 1, z: 0))
                        .rotationEffect(.degrees(cos(angle) * 16))
                        .offset(x: cos(angle) * 85, y: sin(angle) * 56)
                        .scaleEffect(0.8 + sin(angle) * 0.15)
                }
                OracleVoiceOrb(activity: 0.25, discovery: true).frame(width: 108, height: 108)
            }.frame(height: 245)
        }.accessibilityLabel("Searching").accessibilityIdentifier("discovery.loading")
    }
}
