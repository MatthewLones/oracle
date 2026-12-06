import SwiftUI
import UIKit

struct HomeView: View {
    var model = DiscoveryModel()
    var onMessage: (Person) -> Void = { _ in }
    var onSaved: () -> Void = {}
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var call = OracleCallController()
    @State private var memo = OracleMemoRecorder()
    @State private var camera = CaptureCamera()
    @State private var selectedQuestion: ReflectionQuestion?
    @State private var sheet: HomeOracleSheet?
    @State private var pendingReward: ReflectionAward?
    @State private var visible = false
    @State private var rewardTask: Task<Void, Never>?
    private var busy: Bool { call.isBusy || memo.isBusy }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 18) {
                    Spacer(minLength: 8)
                    let diameter = max(180, min(300, geometry.size.width - 70))
                    ZStack {
                        Button { memo.toggle(store: store, question: selectedQuestion) } label: {
                            OracleVoiceOrb(activity: call.isBusy ? call.activity : memo.audio.level, active: visible && sheet == nil, recording: busy)
                                .frame(width: diameter, height: diameter).contentShape(Circle())
                        }.buttonStyle(.plain).disabled(call.isBusy || memo.saving)
                            .accessibilityLabel(memo.isBusy ? "Save audio recording" : "Record audio")
                            .accessibilityIdentifier("oracle.record")
                            .accessibilityValue(memo.audio.isRecording ? "Recording" : "Idle")
                            .anchorPreference(key: RecordingSaveAnchors.self, value: .bounds) { [.orb: $0] }
                        HStack {
                            OracleRoundButton(symbol: call.isBusy ? "phone.down.fill" : "phone", label: call.isBusy ? "End Oracle call" : "Call Oracle", selected: call.isBusy) {
                                OracleFeedback.play(.tap, haptics: store.state.hapticsEnabled)
                                call.toggle(store: store, question: selectedQuestion)
                            }.disabled(memo.isBusy || call.phase == .saving).accessibilityIdentifier("oracle.call")
                                .accessibilityValue(call.phase == .active ? "Connected" : call.phase == .connecting ? "Connecting" : "Idle")
                            Spacer()
                            OracleRoundButton(symbol: "video", label: "Record video") {
                                OracleFeedback.play(.tap, haptics: store.state.hapticsEnabled)
                                Task { await camera.start(video: true) }
                                sheet = .camera(selectedQuestion)
                            }.disabled(busy).accessibilityIdentifier("home.capture.video")
                        }.frame(width: min(350, geometry.size.width - 32))
                            .offset(y: -diameter * 0.43 - (busy ? 34 : 0))
                            .animation(.spring(duration: 0.28, bounce: 0.08), value: busy)

                    }.frame(maxWidth: .infinity).frame(height: diameter + 86)
                    HStack(spacing: 7) {
                        if memo.audio.isRecording {
                            Circle().fill(.red).frame(width: 6, height: 6)
                            Text(RecordingDuration.label(memo.audio.duration)).font(.system(size: 12, design: .monospaced))
                        } else if call.phase == .active {
                            Image(systemName: "phone.fill").font(.system(size: 11)).foregroundStyle(DiscoveryStyle.forest)
                        } else if memo.isBusy || call.phase == .connecting || call.phase == .saving { ProgressView().controlSize(.small) }
                    }.frame(height: 16).foregroundStyle(Color.primary).accessibilityIdentifier("oracle.recording.state")
                    if let question = selectedQuestion {
                        ArcSwipeCard(rightSymbol: "arrow.uturn.backward", rightLabel: "Return to questions", onSwipe: { right in
                            if !right, !store.reflections.reject(ownerID: store.me.id, questionID: question.id) { return false }
                            selectedQuestion = nil
                            return true
                        }) {
                            Button { sheet = .text(question) } label: {
                                HStack(alignment: .top, spacing: 13) {
                                    Text(question.text).font(JournalStyle.heading(25)).tracking(-0.5).multilineTextAlignment(.leading)
                                    Image(systemName: "pencil").font(.system(size: 15)).padding(.top, 5).foregroundStyle(.secondary)
                                }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
                                    .background(JournalStyle.surface.opacity(0.55), in: RoundedRectangle(cornerRadius: 24))
                            }.buttonStyle(.plain).accessibilityIdentifier("oracle.selected-question")
                        }.id(question.id).padding(.horizontal, 24).disabled(busy).opacity(busy ? 0.7 : 1)
                    }
                    OracleRoundButton(symbol: "list.bullet.rectangle", label: "Questions", size: 54) {
                        OracleFeedback.play(.tap, haptics: store.state.hapticsEnabled); sheet = .questions
                    }.disabled(busy).accessibilityIdentifier("home.questions")
                        .accessibilityValue("\(store.availableReflectionQuestions.count) questions available")
                        .overlay(alignment: .topTrailing) {
                            Text("\(store.availableReflectionQuestions.count)").font(.system(size: 10, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(.white).frame(minWidth: 21, minHeight: 21)
                                .background(DiscoveryStyle.forest, in: Circle()).offset(x: 5, y: -3)
                                .accessibilityHidden(true)
                        }
                    Spacer(minLength: 28)
                }.frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }.scrollIndicators(.hidden)
        }.background(JournalStyle.background)
            .onAppear { visible = true; camera.prepare(); receiveAward(); presentRewardIfReady() }
            .task { await CaptureAudioSession.shared.prepareForCapture(); OracleFeedback.prepare() }
            .onChange(of: sheet?.id) { _, id in if id == nil { camera.prepare() } }
            .onDisappear { visible = false; store.oracleFocused = false; rewardTask?.cancel(); rewardTask = nil; memo.finish(); call.end() }
            .onChange(of: scenePhase) { _, phase in if phase == .background { memo.finish(); call.end() } }
            .onChange(of: memo.audio.isRecording) { before, after in if before && !after { memo.finish() } }
            .onChange(of: busy) { _, _ in store.oracleFocused = visible && busy; presentRewardIfReady() }
            .onChange(of: call.phase) { _, _ in presentRewardIfReady() }
            .onChange(of: store.reflections.latestAward?.id) { _, _ in receiveAward(); presentRewardIfReady() }
            .task { await store.recoverOracleCalls() }
            .sheet(item: $sheet, onDismiss: presentRewardIfReady) { selection in
                switch selection {
                case .questions:
                    OracleQuestionList {
                        store.reflections.remember(ownerID: store.me.id, questionID: $0.id)
                        selectedQuestion = $0
                    }.journalSheet().presentationDetents([.medium, .large])
                case .text(let question):
                    OracleTextAnswerSheet(question: question) { receiveAward() }.journalSheet()
                case .camera(let question):
                    AddMediaSheet(date: store.displayDate, videoOnly: true, initialPurpose: question == nil ? .dailyReflection : .note,
                        questionID: question?.id, questionText: question?.text, onSaved: {
                            if question == nil { onSaved() } else { receiveAward() }
                        }, preparedCamera: camera).journalSheet().presentationDetents(question == nil ? [.fraction(0.88), .large] : [.large])
                case .reward(let award):
                    ReflectionRewardSheet(award: award).journalSheet().presentationDetents([.height(520)])
                }
            }
            .alert("Oracle", isPresented: Binding(get: { call.errorMessage != nil || memo.errorMessage != nil }, set: {
                if !$0 { call.errorMessage = nil; memo.errorMessage = nil }
            })) { Button("OK") { call.errorMessage = nil; memo.errorMessage = nil } }
            message: { Text(call.errorMessage ?? memo.errorMessage ?? "") }
    }
    private func receiveAward() {
        guard let award = store.reflections.latestAward, award.ownerID == store.me.id, award.questionID != nil else { return }
        pendingReward = award
    }
    private func presentRewardIfReady() {
        guard visible, !busy, sheet == nil, let award = pendingReward else { return }
        guard rewardTask == nil else { return }
        rewardTask = Task {
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled, visible, !busy, sheet == nil else { rewardTask = nil; return }
            pendingReward = nil; store.reflections.acknowledge(award)
            if selectedQuestion?.id == award.questionID { selectedQuestion = nil }
            sheet = .reward(award); rewardTask = nil
        }
    }
}

private enum HomeOracleSheet: Identifiable {
    case questions, text(ReflectionQuestion), camera(ReflectionQuestion?), reward(ReflectionAward)
    var id: String {
        switch self {
        case .questions: "questions"
        case .text(let question): "text-\(question.id)"
        case .camera: "camera"
        case .reward(let award): "reward-\(award.id)"
        }
    }
}

private struct HomePostPage: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let item: HomeFeedItem
    let pageSize: CGSize
    let active: Bool
    let reels: ReelPlaybackPool
    let onPreviewDate: (Date?) -> Void
    let onSelectDate: (Date) -> Void
    @State private var dateOffset: CGFloat = 0
    @State private var settling = false
    @State private var confirmingDelete = false

    private var calendar: Calendar { JournalCalendar.calendar }
    private var person: Person { store.person(item.personID) ?? store.me }
    private var today: Date { calendar.startOfDay(for: store.displayDate) }
    private var cardWidth: CGFloat { max(44, min(430, pageSize.width - 24)) }
    private var mediaHeight: CGFloat { max(120, pageSize.height - 52) }

    var body: some View {
        VStack(spacing: 8) {
            NavigationLink { PersonDetailView(personID: person.id) } label: {
                HStack(spacing: 8) {
                    AvatarView(person: person, size: 28)
                    Text(person.username).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    if item.photo?.isReflection == true {
                        Image(systemName: "sun.horizon").font(.system(size: 15)).foregroundStyle(.secondary)
                            .accessibilityLabel("Daily reflection")
                    }
                }.frame(width: cardWidth, height: 32).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("feed-author.\(person.id)")
            ZStack {
                if dateOffset != 0 {
                    let step = dateOffset < 0 ? -1 : 1
                    if let date = adjacentDay(step) {
                        datePreview(date)
                            .offset(x: dateOffset + (dateOffset < 0 ? cardWidth + 12 : -cardWidth - 12))
                    }
                }
                currentMedia.offset(x: dateOffset)
            }
            .frame(width: cardWidth, height: mediaHeight)
            .contentShape(Rectangle()).clipped()
            .gesture(HorizontalPanGesture(enabled: !settling, minimumHorizontalRatio: 1.7,
                arbitratesVerticalScroll: true, debugLabel: item.id,
                changed: { translation, _ in
                    guard !settling else { return }
                    let step = translation.width < 0 ? -1 : 1
                    dateOffset = adjacentDay(step) == nil ? translation.width * 0.12 : translation.width * 0.88
                    if abs(translation.width) > 48 { onPreviewDate(adjacentDay(step)) }
                    else { onPreviewDate(nil) }
                }, ended: finishDateDrag))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("person-days.\(item.id)")
            .accessibilityAction(named: "Previous day") { if let day = adjacentDay(-1) { onSelectDate(day) } }
            .accessibilityAction(named: "Next day") { if let day = adjacentDay(1) { onSelectDate(day) } }
        }
        .frame(maxWidth: .infinity, alignment: .top).padding(.bottom, 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("feed-post.\(item.id)")
        .alert("Delete this post?", isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive) { if let photo = item.photo { store.removePhoto(photo.id) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("It will be removed from your journal on this device.") }
    }

    @ViewBuilder private var currentMedia: some View {
        if let photo = item.photo {
            InlineJournalMedia(photo: photo, active: active, autoplay: true, reelControls: true,
                               reelPlayback: MediaLibrary.shared.url(for: photo.filename).map { reels.playback(for: $0) },
                               summaryDrawer: true)
                .overlay(alignment: .topTrailing) {
                    if person.id != store.me.id {
                        NavigationLink { ConversationView(personID: person.id, replyToPhotoID: photo.id) } label: {
                            Image(systemName: "paperplane.fill").font(.system(size: 26, weight: .regular))
                                .foregroundStyle(.white).frame(width: 54, height: 54)
                                .background(.black.opacity(0.28), in: Circle())
                        }.buttonStyle(.plain).accessibilityLabel("Message \(person.name) about this post")
                            .accessibilityIdentifier("post.reply.\(photo.id)")
                            .padding(.trailing, 14).padding(.top, 66)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if person.id == store.me.id {
                        Menu { Button("Delete post", role: .destructive) { confirmingDelete = true } } label: {
                            Image(systemName: "ellipsis").foregroundStyle(.white).frame(width: 42, height: 42)
                                .background(.black.opacity(0.3), in: Circle())
                        }.accessibilityLabel("Post options").accessibilityIdentifier("post.options.\(photo.id)")
                            .padding(12)
                    }
                }
                .frame(width: cardWidth, height: mediaHeight)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .accessibilityElement(children: .contain)
        } else { emptyDay.frame(width: cardWidth, height: mediaHeight) }
    }

    private var emptyDay: some View {
        ContentUnavailableView("A little of everyday", systemImage: "rectangle.stack",
            description: Text("\(person.name) hasn't shared anything on this day."))
            .background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 20))
    }

    @ViewBuilder private func datePreview(_ date: Date) -> some View {
        if let photo = store.feedPhotos(for: person.id, on: date).first {
            MediaThumbnail(photo: photo).frame(width: cardWidth, height: mediaHeight)
                .clipShape(RoundedRectangle(cornerRadius: 20)).allowsHitTesting(false)
        } else { emptyDay.frame(width: cardWidth, height: mediaHeight).allowsHitTesting(false) }
    }

    private func adjacentDay(_ step: Int) -> Date? {
        guard let date = calendar.date(byAdding: .day, value: step, to: item.date), date <= today else { return nil }
        return date
    }

    private func finishDateDrag(_ translation: CGSize, _ velocity: CGSize, _ cancelled: Bool) {
        guard !settling else { return }
        let projected = translation.width + velocity.width * 0.14
        let step = translation.width < 0 ? -1 : 1
        let coherentFlick = translation.width * velocity.width >= 0 && abs(velocity.width) > 500
        guard !cancelled, (abs(translation.width) > cardWidth * 0.27 || (coherentFlick && abs(projected) > cardWidth * 0.4)),
              let day = adjacentDay(step) else {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.08)) { dateOffset = 0 }
            onPreviewDate(nil); return
        }
        settling = true
        if reduceMotion { onSelectDate(day); return }
        withAnimation(.easeOut(duration: 0.17)) { dateOffset = step < 0 ? -cardWidth - 12 : cardWidth + 12 } completion: {
            onSelectDate(day)
        }
    }

}
