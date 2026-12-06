import SwiftUI
import UIKit

struct HomeView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var reels = ReelPlaybackPool()
    @State private var playbackPostID: String?
    @State private var selectedDates: [String: Date] = [:]
    @State private var visiblePostID: String?
    @State private var previewDate: Date?
    @State private var choosingDate = false
    @State private var pickerDate = Date()
    @State private var dayTick = 0
    @State private var visible = false
    @State private var focusTarget: String?
    @State private var focusRevision = 0
    @State private var verticalPhase: ScrollPhase = .idle
    @State private var wallDate = Date()
    @State private var recordingReflection = false
    @State private var showingQuestions = false

    private var calendar: Calendar { JournalCalendar.calendar }
    private var today: Date { calendar.startOfDay(for: store.displayDate) }
    private var items: [HomeFeedItem] { store.homeFeed(selectedDates: selectedDates) }
    private var focused: HomeFeedItem? { items.first { $0.id == (focusTarget ?? visiblePostID) } ?? items.first }
    private var gateDate: Date {
        #if DEBUG
        // Historical fixture days are confined to an explicitly launched Debug demo.
        if ProcessInfo.processInfo.arguments.contains("--snapshot") { return store.displayDate }
        #endif
        return wallDate
    }
    private var feedLocked: Bool { !store.hasDailyReflection(on: gateDate) }
    private var feedCanPlay: Bool { !feedLocked && !choosingDate && !recordingReflection && !showingQuestions }
    private var headingDate: Date { feedLocked ? gateDate : previewDate ?? focused?.date ?? today }
    private var videoURLs: [URL] { items.compactMap { item in
        guard let photo = item.photo, photo.kind == .video else { return nil }
        return MediaLibrary.shared.url(for: photo.filename)
    } }
    private var focusedVideoURL: URL? { focused?.photo.flatMap { $0.kind == .video ? MediaLibrary.shared.url(for: $0.filename) : nil } }
    // Visibility callbacks can arrive after a same-position day replacement.
    // Once scrolling settles, its final anchor is the source of playback truth.
    private var activePostID: String? { verticalPhase == .idle ? (focusTarget ?? visiblePostID) : playbackPostID }
    private var playbackDiagnostics: String {
        #if DEBUG
        return "visible=\(visible); capture=\(store.isCapturingMedia); allowed=\(feedCanPlay); active=\(activePostID ?? "nil"); settled=\(visiblePostID ?? "nil"); focused=\(focused?.id ?? "nil"); phase=\(String(describing: verticalPhase))"
        #else
        return ""
        #endif
    }
    private var warmSignature: String { "\(visible)|\(scenePhase == .active)|\(store.isCapturingMedia)|\(feedCanPlay)|\(focused?.id ?? "")|" + videoURLs.map(\.absoluteString).joined(separator: "|") }


    var body: some View {
        VStack(spacing: 0) {
            heading
            ZStack {
                feedContent
                    .blur(radius: feedLocked ? 20 : 0)
                    .allowsHitTesting(!feedLocked).accessibilityHidden(feedLocked)
                if feedLocked {
                    DailyReflectionGate { recordingReflection = true }
                        .transition(.opacity)
                }
            }
        }
        .background(JournalStyle.background)
        .onAppear {
            visible = true
            if visiblePostID == nil { visiblePostID = items.first?.id }
            playbackPostID = visiblePostID
            if !feedLocked { reels.beginSession() }
        }
        .onDisappear { visible = false; reels.suspendAll() }
        .task(id: warmSignature) {
            guard visible, scenePhase == .active, !store.isCapturingMedia, feedCanPlay else { reels.suspendAll(); return }
            reels.beginSession()
            await reels.updateWindow(orderedURLs: videoURLs, focused: focusedVideoURL)
        }
        .onChange(of: store.state.seed.photos) { _, _ in
            if !items.contains(where: { $0.id == visiblePostID }) { visiblePostID = items.first?.id }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                wallDate = Date()
                let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: wallDate)) ?? wallDate.addingTimeInterval(60)
                do { try await Task.sleep(for: .seconds(min(60, max(0.2, nextDay.timeIntervalSinceNow + 0.1)))) }
                catch { return }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in wallDate = Date() }
        .sheet(isPresented: $recordingReflection) {
            AddMediaSheet(date: gateDate, initialPurpose: .dailyReflection).journalSheet()
        }
        .sheet(isPresented: $showingQuestions) { QuestionMasterDrawer().journalSheet() }
        .sheet(isPresented: $choosingDate) {
            DatePicker("Date", selection: $pickerDate, in: ...today, displayedComponents: .date)
                .datePickerStyle(.graphical).labelsHidden().padding(16)
                .accessibilityIdentifier("home-calendar")
                .onChange(of: pickerDate) { _, date in
                    if let personID = focused?.personID { select(date, for: personID) }
                    choosingDate = false
                }
                .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
                .presentationBackground(JournalStyle.background)
        }
        .sensoryFeedback(.impact(weight: .light, intensity: 0.5), trigger: dayTick) { _, _ in store.state.hapticsEnabled }
    }

    private var feedContent: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(items) { item in
                        GeometryReader { geometry in
                            if let event = item.event {
                                EventFeedCard(event: event).frame(width: geometry.size.width, height: geometry.size.height)
                            } else {
                                HomePostPage(item: item, pageSize: geometry.size,
                                    active: feedCanPlay && visible && scenePhase == .active && activePostID == item.id,
                                    reels: reels,
                                    onPreviewDate: { previewDate = $0 },
                                    onSelectDate: { select($0, for: item.personID) })
                            }
                        }
                        .containerRelativeFrame(.vertical, alignment: .top)
                        .id(item.id)
                    }
                }.scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
            .scrollPosition(id: $visiblePostID, anchor: .top)
            .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.6) { ids in
                // Keep only the majority-visible page audible, including mid-drag.
                guard focusTarget == nil, ids.count == 1, let id = ids.first, items.contains(where: { $0.id == id }) else { return }
                playbackPostID = id
            }
            .scrollIndicators(.hidden)
            .accessibilityIdentifier("home-feed").accessibilityValue(playbackDiagnostics)
            .refreshable { await store.refresh() }
            .onChange(of: visiblePostID) { _, id in
                previewDate = nil
                if verticalPhase == .idle { playbackPostID = id }
            }
            .onScrollPhaseChange { _, phase in
                verticalPhase = phase
                if phase == .tracking || phase == .interacting { focusTarget = nil }
                if phase == .idle { playbackPostID = visiblePostID }
            }
            .onChange(of: focusRevision) { _, _ in
                guard let target = focusTarget else { return }
                let revision = focusRevision
                // Replaced posts must be laid out before restoring their anchor.
                Task { @MainActor in
                    await Task.yield()
                    guard focusRevision == revision, focusTarget == target else { return }
                    proxy.scrollTo(target, anchor: .top)
                    visiblePostID = target
                    playbackPostID = target
                    focusTarget = nil
                }
            }
        }
    }

    private var heading: some View {
        HStack {
            Menu {
                Button("Today") { if let id = focused?.personID { select(today, for: id) } }
                Button("Yesterday") {
                    if let id = focused?.personID, let date = calendar.date(byAdding: .day, value: -1, to: today) { select(date, for: id) }
                }
                Button("Choose a Date") { pickerDate = headingDate; choosingDate = true }
            } label: {
                Text(headingDate.formatted(.dateTime.month(.abbreviated).day()))
                    .font(JournalStyle.heading()).tracking(-1.5)
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .contentTransition(.numericText(value: -headingDate.timeIntervalSinceReferenceDate))
                    .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.08), value: headingDate)
            }.buttonStyle(.plain).fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel(headingDate.formatted(.dateTime.month(.abbreviated).day()))
                .accessibilityHint("Choose a day for this person")
                .accessibilityIdentifier("home-date").accessibilityAddTraits(.isHeader)
                .disabled(feedLocked)
            Spacer()
            Button { showingQuestions = true } label: {
                Image(systemName: "questionmark.bubble").font(.system(size: 20, weight: .regular))
                    .frame(width: 42, height: 42).background(JournalStyle.field, in: Circle())
            }.buttonStyle(.plain).accessibilityLabel("Question Master").accessibilityIdentifier("home.questions")
        }.padding(.horizontal, 16).padding(.top, 22).padding(.bottom, 18)
    }

    private func select(_ date: Date, for personID: String) {
        let day = min(today, calendar.startOfDay(for: date))
        guard selectedDates[personID] != day || focused?.date != day else { previewDate = nil; return }
        // Replace only this author's daily posts and retain a stable vertical
        // anchor. No date change can replace another author's feed content.
        var transaction = Transaction(); transaction.disablesAnimations = true
        withTransaction(transaction) {
            selectedDates[personID] = day
            let target = items.first { $0.personID == personID && $0.event == nil }?.id
            focusTarget = target
            visiblePostID = target
            playbackPostID = target
            focusRevision += 1
            previewDate = nil
        }
        dayTick += 1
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
