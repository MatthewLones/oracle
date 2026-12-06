import AVFoundation
import SwiftUI

struct ProfileView: View {
    let personID: String
    var suppliedPerson: Person? = nil
    @Environment(AppStore.self) private var store
    @State private var settings = false
    @State private var integrations = false
    @State private var questionHistory = false
    @State private var planningConversation = false
    @State private var knowledgeOpen = false
    @State private var noteToExpand: String?
    @State private var allNotes = false
    @State private var allSources = false
    @State private var captureDate: ProfileCaptureDate?
    @State private var selectedRecording: JournalPhoto?
    @State private var recordedSeconds = 0.0
    private var person: Person { store.person(personID) ?? suppliedPerson ?? store.me }
    private var isMe: Bool { personID == store.me.id }
    private var recordings: [JournalPhoto] { isMe ? store.photos(for: personID).filter { $0.kind != .photo } : [] }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    OracleProfileCard(person: person, recordings: recordings, recordedSeconds: recordedSeconds,
                                      onSettings: { settings = true }, onQuestions: isMe ? { questionHistory = true } : nil).padding(.top, 18)
                    if isMe { integrationRow.padding(.top, 8) }
                    if isMe { knowledge.padding(.vertical, 10) }
                    else { connection.padding(.top, 12) }
                    if !isMe {
                        SharedActivitiesSection(personID: personID, onMessage: { planningConversation = true })
                            .padding(.horizontal, 20).accessibilityElement(children: .contain).accessibilityIdentifier("profile.adventures")
                    }
                    if isMe {
                        sectionHeading("Notes", identifier: "notes") { noteToExpand = nil; allNotes = true }.padding(.top, 30)
                        ForEach(journalDays.prefix(2)) { day in
                            DailyJournalDayView(personID: personID, day: day) { noteToExpand = day.id; allNotes = true }
                        }
                    }
                    if isMe {
                    sectionHeading("Source files", identifier: "sources") { allSources = true }.padding(.top, 34)
                    ForEach(store.recordingDays(for: personID).prefix(2)) { day in
                        dayRow(day, tileWidth: max(72, (geometry.size.width - 40) / 4.15))
                    }
                    }
                }.padding(.bottom, 24)
            }.scrollIndicators(.hidden).accessibilityIdentifier("profile.recordings")
        }
        .background(JournalStyle.background)
        .sheet(isPresented: $settings) { SettingsSheet().journalSheet() }
        .sheet(isPresented: $integrations) { OracleIntegrationsSheet().journalSheet().presentationDetents([.large]).presentationDragIndicator(.visible) }
        .sheet(item: $captureDate) { selection in AddMediaSheet(date: selection.date).journalSheet() }
        .sheet(item: $selectedRecording) { recording in
            if recording.oracleCall != nil { OracleCallDetailView(recording: recording) }
            else {
                NavigationStack {
                    InlineJournalMedia(photo: recording).background(JournalStyle.background)
                        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { selectedRecording = nil } } }
                }.journalSheet()
            }
        }
        .sheet(isPresented: $questionHistory) { QuestionHistoryView().journalSheet() }
        .navigationDestination(isPresented: $knowledgeOpen) { OracleKnowledgeView(person: person) }
        .navigationDestination(isPresented: $allNotes) {
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 24) {
                        ForEach(journalDays) { day in DailyJournalDayView(personID: personID, day: day).id(day.id) }
                    }.padding(.vertical, 20)
                }.task { if let noteToExpand { reader.scrollTo(noteToExpand, anchor: .top) } }
            }.background(JournalStyle.background).navigationTitle("Notes").navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
                .accessibilityIdentifier("profile.notes.full")
        }
        .navigationDestination(isPresented: $allSources) {
            GeometryReader { geometry in
                ScrollView {
                    LazyVStack(spacing: 24) {
                        ForEach(store.recordingDays(for: personID)) { day in
                            dayRow(day, tileWidth: max(72, (geometry.size.width - 40) / 4.15))
                        }
                    }.padding(.vertical, 20)
                }.scrollIndicators(.hidden)
            }.background(JournalStyle.background).navigationTitle("Source files").navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
                .accessibilityIdentifier("profile.sources.full")
        }
        .navigationDestination(isPresented: $planningConversation) { ConversationView(personID: personID) }
        .task(id: recordings.map(\.id).joined(separator: "|")) {
            var total = 0.0
            for recording in recordings {
                guard !Task.isCancelled else { return }
                if let duration = recording.oracleCall?.duration { total += duration }
                else if let url = MediaLibrary.shared.url(for: recording.filename),
                        let duration = await RecordingDurationCache.shared.duration(url) { total += duration }
            }
            if !Task.isCancelled { recordedSeconds = total }
        }
    }
    private var journalDays: [DailyJournalDay] {
        store.journal.days(ownerID: personID, validPostIDs: Set(recordings.map(\.id)), today: store.displayDate)
    }
    private func sectionHeading(_ title: String, identifier: String, open: @escaping () -> Void) -> some View {
        HStack {
            Text(title).font(JournalStyle.heading(34)).tracking(-0.6).lineLimit(1).minimumScaleFactor(0.8)
            Spacer()
            Button(action: open) { Image(systemName: "ellipsis").font(.system(size: 26)).frame(width: 44, height: 44) }
                .buttonStyle(.plain).accessibilityLabel("View all \(title.lowercased())")
                .accessibilityIdentifier("profile.\(identifier).more")
        }.padding(.horizontal, 24)
    }
    private var connection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Your connection").font(JournalStyle.heading(26)).tracking(-0.5)
            Text(OraclePublicProfileData.connection(personID: personID)).font(.system(size: 15)).lineSpacing(5).foregroundStyle(.secondary)
            if let friend = OraclePortrait.mutualFriend(personID, store: store) {
                Label("Knows \(friend.name)", systemImage: "person.2").font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }.padding(.horizontal, 24).accessibilityIdentifier("profile.connection")
    }
    private var knowledge: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeading("What Oracle knows", identifier: "knowledge") { knowledgeOpen = true }
            Text(OraclePortrait.sketch(personID).values).font(.system(size: 15)).lineSpacing(5)
                .foregroundStyle(.secondary).lineLimit(3).padding(.horizontal, 24)
            Button("Read more") { knowledgeOpen = true }.font(.system(size: 13, weight: .medium))
                .buttonStyle(.plain).padding(.horizontal, 24).accessibilityIdentifier("profile.knowledge.read")
        }.accessibilityElement(children: .contain).accessibilityIdentifier("profile.knowledge")
    }
    private var integrationRow: some View {
        Button { integrations = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "link").font(.system(size: 18))
                Text("Integrations").font(.system(size: 15, weight: .medium))
                Spacer()
                Text("\(store.integrations.connections(ownerID: store.me.id).filter { !$0.demo }.count)").foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(.secondary)
            }.padding(18).background(JournalStyle.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 20))
        }.buttonStyle(.plain).padding(.horizontal, 20).accessibilityIdentifier("profile.integrations")
    }
    private func dayRow(_ day: RecordingDay, tileWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(day.date.formatted(.dateTime.month(.wide).day())).font(.system(size: 15, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Menu {
                    if isMe {
                        Button("Add recording", systemImage: "record.circle") { captureDate = ProfileCaptureDate(date: day.date) }
                    }
                    let urls = day.recordings.compactMap { MediaLibrary.shared.url(for: $0.filename) }
                    if !urls.isEmpty {
                        ShareLink(items: urls) { Label("Share recordings", systemImage: "square.and.arrow.up") }
                    }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 20, weight: .bold))
                        .frame(width: 34, height: 32).contentShape(Rectangle())
                }.accessibilityLabel("Options for \(day.date.formatted(.dateTime.month(.wide).day()))")
                    .accessibilityIdentifier("profile.day.options.\(day.date.timeIntervalSince1970)")
            }.padding(.horizontal, 20)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 2) {
                    ForEach(day.recordings) { recording in
                        Button { selectedRecording = recording } label: {
                            ProfileRecordingTile(recording: recording).frame(width: tileWidth, height: tileWidth * 1.34)
                        }.buttonStyle(.plain)
                            .accessibilityLabel(recording.kind == .audio ? "Play audio recording" : "Play video recording")
                            .accessibilityIdentifier("profile.recording.\(recording.id)")
                            .contextMenu {
                                if let url = MediaLibrary.shared.url(for: recording.filename) {
                                    ShareLink(item: url) { Label("Share recording", systemImage: "square.and.arrow.up") }
                                }
                                if isMe {
                                    Button("Delete recording", systemImage: "trash", role: .destructive) { store.removePhoto(recording.id) }
                                }
                            }
                    }
                    if isMe {
                        Button { captureDate = ProfileCaptureDate(date: day.date) } label: {
                            Image(systemName: "plus").font(.system(size: 34, weight: .regular))
                                .frame(width: tileWidth, height: tileWidth * 1.34)
                                .background(JournalStyle.field).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("Add recording on \(day.date.formatted(.dateTime.month(.wide).day()))")
                            .accessibilityIdentifier("profile.day.add.\(day.date.timeIntervalSince1970)")
                    }
                    ForEach(0..<max(0, 5 - day.recordings.count - (isMe ? 1 : 0)), id: \.self) { _ in
                        JournalStyle.field.frame(width: tileWidth, height: tileWidth * 1.34).accessibilityHidden(true)
                    }
                }.clipShape(RoundedRectangle(cornerRadius: 18))
            }.scrollIndicators(.hidden).contentMargins(.horizontal, 16, for: .scrollContent)
        }
    }
}

private struct ProfileCaptureDate: Identifiable {
    let date: Date
    var id: Date { date }
}

private struct ProfileRecordingTile: View {
    let recording: JournalPhoto
    @State private var duration: Double?
    @State private var samples: [Double] = []
    var body: some View {
        GeometryReader { geometry in
          ZStack(alignment: .bottom) {
            if recording.kind == .audio {
                if recording.oracleCall != nil { Color.mint.opacity(0.13) }
                else { JournalStyle.field }
                AudioWaveform(samples: samples).padding(.horizontal, 9).padding(.bottom, 20).padding(.top, 15)
            } else {
                MediaThumbnail(photo: recording, showsPlaySymbol: false)
                    .frame(width: geometry.size.width, height: geometry.size.height).clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.5)], startPoint: .center, endPoint: .bottom)
            }
            Text(RecordingDuration.label(duration)).font(.system(size: 14, weight: .semibold))
                .foregroundStyle(recording.kind == .audio ? Color.primary : Color.white)
                .padding(.bottom, 7).frame(maxWidth: .infinity)
                .accessibilityIdentifier("profile.duration.\(recording.id)")
          }.frame(width: geometry.size.width, height: geometry.size.height).clipped()
              .overlay(alignment: .topLeading) {
                  if recording.oracleCall != nil {
                      Label("Oracle", systemImage: "phone.bubble").font(.system(size: 9, weight: .semibold))
                          .padding(.horizontal, 6).padding(.vertical, 4)
                          .background(JournalStyle.background, in: Capsule()).padding(5)
                  }
              }
        }
        .task(id: recording.filename) {
            guard let url = MediaLibrary.shared.url(for: recording.filename) else { return }
            if let seconds = recording.oracleCall?.duration { duration = seconds }
            else if let seconds = await RecordingDurationCache.shared.duration(url), !Task.isCancelled { duration = seconds }
            if recording.kind == .audio {
                let waveform = await Task.detached(priority: .utility) { CaptureAudio.waveformSamples(url) }.value
                if !Task.isCancelled { samples = waveform }
            }
        }
    }
}

enum RecordingDuration {
    static func label(_ seconds: Double?) -> String {
        guard let seconds, seconds.isFinite, seconds >= 0, seconds < Double(Int.max) else { return "--:--" }
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

struct PersonDetailView: View {
    let personID: String
    var body: some View {
        ProfileView(personID: personID).navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
    }
}
