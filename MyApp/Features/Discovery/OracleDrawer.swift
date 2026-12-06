import SwiftUI

/// Compose, review, thinking and results share this one native sheet and model.
struct OracleDrawer: View {
    let model: DiscoveryModel
    var onMessage: (Person) -> Void = { _ in }
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var queryFocused: Bool
    @State private var voice = OracleVoiceInput()
    @State private var path: [DiscoveryCandidate] = []
    @State private var feedback = 0
    @State private var showsFilters = false

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                switch model.oracleStage {
                case .compose, .review: composition
                case .thinking: thinking
                case .results: results
                }
            }
            .background(JournalStyle.background)
            .navigationTitle("").navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close Oracle").accessibilityIdentifier("discovery.drawer.close")
                }
            }
            .navigationDestination(for: DiscoveryCandidate.self) { candidate in
                candidateDetail(candidate).navigationTitle("A possible connection")
                    .navigationBarTitleDisplayMode(.inline).toolbarRole(.editor)
            }
        }
        .accessibilityIdentifier("oracle.drawer")
        .sensoryFeedback(.success, trigger: feedback) { _, _ in store.state.hapticsEnabled }
        .onAppear { model.prepareOracleForOpening() }
        .onDisappear { voice.cancel() }
        .onChange(of: scenePhase) { _, phase in
            // A system permission alert briefly makes the scene inactive.
            // Let that pending request return its grant/denial to the drawer.
            if phase == .background || (phase == .inactive && !voice.isPreparing) { voice.cancel() }
        }
        .task(id: model.oracleStage) {
            guard model.oracleStage == .thinking else { return }
            do {
                try await Task.sleep(for: .milliseconds(reduceMotion ? 350 : 1400))
                try Task.checkCancellation()
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.4)) { model.finishOracleSearch() }
            } catch {
                // A closed sheet keeps a recoverable query, not a runaway task.
                if model.oracleStage == .thinking { model.oracleStage = .review }
            }
        }
    }

    private var composition: some View {
        @Bindable var model = model
        return ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                OracleOrb(size: 150, active: false).frame(maxWidth: .infinity).padding(.vertical, 18)
                voiceControl
                VStack(alignment: .leading, spacing: 10) {
                    TextField("I'd love to meet someone who…", text: $model.prompt, axis: .vertical)
                        .font(.system(size: 17)).lineSpacing(5).lineLimit(4...8)
                        .focused($queryFocused).submitLabel(.done)
                        .onSubmit { queryFocused = false }
                        .padding(18).background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 22))
                        .overlay(RoundedRectangle(cornerRadius: 22).stroke(JournalStyle.line, lineWidth: 0.7))
                        .accessibilityIdentifier("discovery.prompt")
                }
                if !model.oracleTranscript.isEmpty {
                    DisclosureGroup("Original voice transcript") {
                        Text(model.oracleTranscript).font(.footnote).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
                    }.font(.footnote).tint(.secondary)
                }
                filterControls
                if let error = model.persistenceError {
                    Label(error, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.red)
                }
                Button {
                    queryFocused = false
                    if model.oracleStage == .review {
                        if model.submitOracleQuery() { feedback += 1 }
                    } else { model.reviewOracleQuery() }
                } label: {
                    HStack {
                        Text(model.oracleStage == .review ? "Find my people" : "Review query")
                        Spacer()
                        Image(systemName: "arrow.right")
                    }.padding(.horizontal, 6)
                }.buttonStyle(DiscoveryPrimaryButton())
                    .disabled(model.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || voice.isBusy)
                    .accessibilityIdentifier(model.oracleStage == .review ? "oracle.submit" : "oracle.review")
            }.padding(22).padding(.bottom, 20)
        }.scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
            .accessibilityIdentifier("oracle.compose")
    }

    private var voiceControl: some View {
        VStack(spacing: 10) {
            Button {
                queryFocused = false
                if voice.audio.isRecording {
                    Task {
                        if let transcript = await voice.finish() {
                            model.oracleTranscript = transcript
                            model.prompt = transcript
                            model.reviewOracleQuery()
                            feedback += 1
                        }
                    }
                } else { Task { await voice.begin() } }
            } label: {
                HStack(spacing: 13) {
                    ZStack {
                        Circle().fill(voice.audio.isRecording ? Color.red.opacity(0.12) : DiscoveryStyle.green.opacity(0.12))
                        if voice.isPreparing || voice.isTranscribing { ProgressView() }
                        else { Image(systemName: voice.audio.isRecording ? "stop.fill" : "mic.fill").font(.system(size: 23)) }
                    }.frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(voice.isTranscribing ? "Listening to your words…" : voice.isPreparing ? "Preparing voice…" : voice.audio.isRecording ? "Tap to finish" : "Speak to Oracle")
                            .font(.system(size: 17, weight: .semibold))
                        if voice.audio.isRecording {
                            Text("\(Int(voice.audio.duration))s").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    if voice.audio.isRecording {
                        AudioWaveform(samples: voice.audio.samples).frame(width: 48, height: 30)
                    }
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(DiscoveryStyle.green.opacity(0.06), in: RoundedRectangle(cornerRadius: 24))
                    .overlay(RoundedRectangle(cornerRadius: 24).stroke(DiscoveryStyle.green.opacity(0.22), lineWidth: 1))
            }.buttonStyle(.plain).disabled(voice.isPreparing || voice.isTranscribing)
                .accessibilityLabel(voice.audio.isRecording ? "Finish Oracle recording" : "Record Oracle query")
                .accessibilityIdentifier("oracle.voice")
            if voice.isBusy {
                Button("Cancel recording") { voice.cancel() }.font(.footnote).buttonStyle(.plain)
                    .accessibilityIdentifier("oracle.voice.cancel")
            }
            if let error = voice.error {
                Text(error).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("oracle.voice.error")
            }
        }
    }

    private var filterControls: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 0) {
            // Keep the toggle's identifier on the button itself. An identifier
            // on DisclosureGroup can propagate to its expanded picker children.
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { showsFilters.toggle() }
            } label: {
                HStack {
                    Label("Refine your search", systemImage: "slider.horizontal.3")
                    Spacer()
                    Image(systemName: showsFilters ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                }.font(.subheadline).frame(minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(DiscoveryStyle.green)
                .accessibilityValue(showsFilters ? "Expanded" : "Collapsed")
                .accessibilityIdentifier("oracle.filters")
            if showsFilters {
                VStack(spacing: 12) {
                    Picker("Connections", selection: $model.options.degree) {
                        ForEach(DiscoveryDegree.allCases) { Text($0.rawValue).tag($0) }
                    }.accessibilityIdentifier("discovery.filter.degree")
                    Picker("Location", selection: $model.options.location) {
                        ForEach(DiscoveryScope.locations) { Text($0.rawValue).tag($0) }
                    }.accessibilityIdentifier("discovery.filter.scope")
                    Picker("Age range", selection: $model.options.preferences.ageRange) {
                        ForEach(DiscoveryAgeRange.allCases) { Text($0.rawValue).tag($0) }
                    }.accessibilityIdentifier("discovery.filter.age")
                    Picker("Gender", selection: $model.options.preferences.gender) {
                        ForEach(DiscoveryGender.allCases) { Text($0.rawValue).tag($0) }
                    }.accessibilityIdentifier("discovery.filter.gender")
                }.font(.subheadline).padding(.top, 10).tint(DiscoveryStyle.green)
            }
        }
    }

    private var thinking: some View {
        VStack(spacing: 26) {
            Spacer()
            OracleOrb(size: 190, active: true)
            Text(model.oracleSubmittedQuery).font(.subheadline).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).lineLimit(5)
            ProgressView().tint(DiscoveryStyle.green)
            Spacer()
            Button("Edit query") { model.oracleStage = .review }.buttonStyle(.plain).font(.subheadline)
        }.padding(28).frame(maxWidth: .infinity).accessibilityIdentifier("oracle.thinking")
    }

    private var results: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(model.oracleSubmittedQuery).font(.subheadline).foregroundStyle(.secondary)
                }.padding(.bottom, 4)
                ForEach(Array(model.oracleResults.enumerated()), id: \.element.id) { index, candidate in
                    VStack(spacing: 14) {
                        Button { path.append(candidate) } label: {
                            DiscoveryPreviewCard(seed: candidate.seed, story: candidate.story, interactive: true)
                        }.buttonStyle(.plain).accessibilityLabel("Review possible connection \(index + 1)")
                            .accessibilityIdentifier("discovery.candidate.\(candidate.id)")
                        candidateActions(candidate, returnToResults: false)
                    }
                    .modifier(DiscoveryScrollArrival(index: index))
                }
                if model.oracleResults.isEmpty {
                    ContentUnavailableView("You've reviewed everyone", systemImage: "checkmark.circle",
                        description: Text(""))
                        .padding(.vertical, 20).accessibilityIdentifier("oracle.results.complete")
                }
                if let error = model.persistenceError { Text(error).font(.footnote).foregroundStyle(.red) }
                Button {
                    model.newOracleQuery()
                } label: { Label("New search", systemImage: "arrow.clockwise") }
                    .buttonStyle(DiscoveryNeutralButton()).accessibilityIdentifier("oracle.new-search")
                Button("Done for now") { dismiss() }.frame(maxWidth: .infinity, minHeight: 44)
                    .buttonStyle(.plain).accessibilityIdentifier("oracle.results.done")
            }.padding(22).padding(.bottom, 20)
        }.scrollIndicators(.hidden).accessibilityIdentifier("oracle.results")
    }

    private func candidateDetail(_ candidate: DiscoveryCandidate) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 16) {
                    DiscoveryAnonymousAvatar(seed: candidate.seed).frame(width: 76, height: 76).clipShape(Circle())
                    VStack(alignment: .leading, spacing: 6) {
                        Text("A possible connection").font(JournalStyle.heading(27)).tracking(-0.6)
                        Text("Sample profile · identity opens after a mutual yes").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text("A little about them").font(JournalStyle.heading(25))
                Text(candidate.story).font(.body).lineSpacing(6)
                VStack(alignment: .leading, spacing: 8) {
                    DiscoveryEyebrow(text: "What brought you here")
                    Text(model.oracleSubmittedQuery).font(.subheadline).foregroundStyle(.secondary)
                }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
                    .background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 22))
                candidateActions(candidate, returnToResults: true)
            }.padding(22)
        }.scrollIndicators(.hidden).background(JournalStyle.background)
    }

    private func candidateActions(_ candidate: DiscoveryCandidate, returnToResults: Bool) -> some View {
        HStack(spacing: 12) {
            Button("Pass") {
                let saved = withAnimation(reduceMotion ? nil : .smooth) { model.pass(candidate) }
                if saved {
                    feedback += 1
                    if returnToResults { path.removeAll() }
                }
            }.buttonStyle(OutlineButtonStyle()).accessibilityIdentifier("discovery.candidate.pass.\(candidate.id)")
            Button("Approve") {
                if model.reachOut(to: candidate) != nil {
                    feedback += 1
                    if returnToResults { path.removeAll() }
                }
            }.buttonStyle(OutlineButtonStyle()).accessibilityIdentifier("discovery.candidate.request.\(candidate.id)")
        }
    }
}

struct OracleOrb: View {
    var size: CGFloat = 180
    var active = true
    var body: some View {
        CrystalDropView(phase: active ? .thinking : .idle)
            .frame(width: size * 1.35, height: size * 1.35)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
