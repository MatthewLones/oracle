import SwiftUI
import UIKit

struct HomeView: View {
    var model = DiscoveryModel()
    var onMessage: (Person) -> Void = { _ in }
    var onSaved: () -> Void = {}
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var call = OracleCallController()
    @State private var showingSettings = false
    @State private var showingQuestions = false
    @State private var capture: HomeCapture?
    @State private var visible = false

    var body: some View {
        VStack(spacing: 0) {
            header
            GeometryReader { geometry in
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 12) {
                            let diameter = min(292.0, geometry.size.width - 48)
                            ZStack(alignment: .top) {
                                Button { call.toggle(store: store) } label: {
                                    OracleVoiceOrb(activity: call.activity, active: visible)
                                        .frame(width: diameter, height: diameter).contentShape(Circle())
                                }.buttonStyle(.plain).disabled(call.phase == .saving)
                                    .accessibilityLabel(call.isBusy ? "End Oracle call" : "Call Oracle")
                                    .accessibilityIdentifier("oracle.call")
                                    .accessibilityValue(call.phase == .active ? "Connected" : call.phase == .connecting ? "Connecting" : "Idle")
                                HStack {
                                    captureButton("video", label: "Record video", kind: .video)
                                    Spacer()
                                    captureButton("waveform", label: "Record audio", kind: .audio)
                                }.frame(width: diameter - 10).offset(y: 4)
                            }
                            Group {
                                if call.phase == .connecting || call.phase == .saving { ProgressView().controlSize(.small) }
                                else if call.phase == .active { Circle().fill(.red).frame(width: 6, height: 6) }
                                else { Color.clear.frame(width: 6, height: 6) }
                            }.frame(height: 14)
                            if !call.fragments.isEmpty {
                                OracleTranscriptView(fragments: call.fragments)
                                Color.clear.frame(height: 1).id("transcript-bottom")
                            }
                        }.frame(maxWidth: .infinity, minHeight: call.fragments.isEmpty ? geometry.size.height : nil,
                                alignment: call.fragments.isEmpty ? .center : .top)
                            .padding(.top, call.fragments.isEmpty ? 0 : 16)
                            .padding(.bottom, 18)
                    }.scrollIndicators(.hidden)
                        .onChange(of: call.fragments.count) { _, _ in
                            withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("transcript-bottom", anchor: .bottom) }
                        }
                }
            }
        }.background(JournalStyle.background)
            .onAppear { visible = true }
            .onDisappear { visible = false; call.end() }
            .onChange(of: scenePhase) { _, phase in if phase == .background { call.end() } }
            .task { await store.recoverOracleCalls() }
            .sheet(isPresented: $showingSettings) { SettingsSheet().journalSheet() }
            .sheet(isPresented: $showingQuestions) { QuestionMasterDrawer().journalSheet() }
            .sheet(item: $capture) { selection in
                AddMediaSheet(date: store.displayDate, initialKind: selection.kind, onSaved: onSaved).journalSheet()
            }
            .alert("Oracle", isPresented: Binding(get: { call.errorMessage != nil }, set: { if !$0 { call.errorMessage = nil } })) {
                Button("OK") { call.errorMessage = nil }
            } message: { Text(call.errorMessage ?? "") }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(store.displayDate.formatted(.dateTime.month(.abbreviated).day()))
                .font(JournalStyle.heading()).tracking(-1.5).lineLimit(1)
                .accessibilityIdentifier("home-date").accessibilityAddTraits(.isHeader)
            Spacer()
            CircleIconButton(symbol: "gearshape", label: "Settings", size: 42) { showingSettings = true }
                .accessibilityIdentifier("home.settings").disabled(call.isBusy)
            Button { showingQuestions = true } label: {
                Image(systemName: "questionmark.bubble").font(.system(size: 20)).frame(width: 42, height: 42)
                    .background(JournalStyle.field, in: Circle())
            }.buttonStyle(.plain).accessibilityLabel("Question Master").accessibilityIdentifier("home.questions")
                .disabled(call.isBusy)
        }.padding(.horizontal, 16).padding(.top, 22).padding(.bottom, 18)
    }
    private func captureButton(_ symbol: String, label: String, kind: MediaKind) -> some View {
        Button { capture = HomeCapture(kind: kind) } label: {
            Image(systemName: symbol).font(.system(size: 17)).frame(width: 42, height: 42)
                .background(JournalStyle.background, in: Circle())
                .overlay(Circle().stroke(JournalStyle.line, lineWidth: 0.7))
                .shadow(color: .black.opacity(0.08), radius: 7, y: 3)
        }.buttonStyle(.plain).disabled(call.isBusy || store.isCapturingMedia)
            .accessibilityLabel(label).accessibilityIdentifier("home.capture.\(kind == .audio ? "audio" : "video")")
    }
}

private struct HomeCapture: Identifiable {
    let kind: MediaKind
    var id: String { kind.rawValue }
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
