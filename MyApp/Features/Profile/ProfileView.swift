import AVFoundation
import SwiftUI

struct ProfileView: View {
    let personID: String
    var suppliedPerson: Person? = nil
    @Environment(AppStore.self) private var store
    @State private var settings = false
    @State private var captureDate: ProfileCaptureDate?
    @State private var selectedRecording: JournalPhoto?
    @State private var showingStatistics = false
    @State private var recordedSeconds = 0.0
    private var person: Person { store.person(personID) ?? suppliedPerson ?? store.me }
    private var isMe: Bool { personID == store.me.id }
    private var recordings: [JournalPhoto] { store.photos(for: personID).filter { $0.kind != .photo } }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    profileCard.padding(.top, 18)
                    ForEach(store.recordingDays(for: personID)) { day in
                        dayRow(day, tileWidth: max(72, (geometry.size.width - 40) / 4.15))
                    }
                }.padding(.bottom, 24)
            }.scrollIndicators(.hidden).accessibilityIdentifier("profile.recordings")
        }
        .background(JournalStyle.background)
        .sheet(isPresented: $settings) { SettingsSheet().journalSheet() }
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
    private var profileCard: some View {
        ZStack {
            VStack(alignment: .leading, spacing: 20) {
                identity
                contacts
                actions
            }.rotation3DEffect(.degrees(showingStatistics ? 180 : 0), axis: (x: 0, y: 1, z: 0))
                .opacity(showingStatistics ? 0 : 1).accessibilityHidden(showingStatistics)
                .allowsHitTesting(!showingStatistics)
            VStack(spacing: 22) {
                statistic("Total recordings", value: String(recordings.count), identifier: "count")
                statistic("Minutes recorded", value: (recordedSeconds / 60).formatted(.number.precision(.fractionLength(0...1))), identifier: "minutes")
                statistic("Recording streak", value: String(ProfileRecordingStatistics.streak(for: recordings, now: store.displayDate)), identifier: "streak")
            }.padding(.horizontal, 24)
                .rotation3DEffect(.degrees(showingStatistics ? 0 : -180), axis: (x: 0, y: 1, z: 0))
                .opacity(showingStatistics ? 1 : 0).accessibilityHidden(!showingStatistics)
                .allowsHitTesting(showingStatistics)
        }.padding(.vertical, 22).frame(maxWidth: .infinity, minHeight: 255)
            .background(.white, in: RoundedRectangle(cornerRadius: 28))
            .contentShape(RoundedRectangle(cornerRadius: 28))
            .shadow(color: .black.opacity(0.09), radius: 16, x: 0, y: 7)
            .padding(.horizontal, 16)
            .onTapGesture { flipCard() }
            .accessibilityElement(children: .contain).accessibilityIdentifier("profile.card")
            .accessibilityValue(showingStatistics ? "Statistics" : "Profile")
            .accessibilityAction(named: showingStatistics ? "Show profile" : "Show statistics") { flipCard() }
    }
    private func statistic(_ title: String, value: String, identifier: String) -> some View {
        HStack {
            Text(title).font(.system(size: 15)).foregroundStyle(.gray)
            Spacer()
            Text(value).font(JournalStyle.heading(34)).foregroundStyle(.black)
                .accessibilityIdentifier("profile.statistics.\(identifier)")
        }
    }
    private func flipCard() {
        withAnimation(.spring(duration: 0.5, bounce: 0.08)) { showingStatistics.toggle() }
    }
    private var identity: some View {
        HStack(alignment: .center, spacing: 18) {
            VStack(alignment: .leading, spacing: 3) {
                Text(person.username).font(JournalStyle.heading(43)).tracking(-1.3).foregroundStyle(.black)
                    .lineLimit(1).minimumScaleFactor(0.5).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("profile.username")
                Text(person.name).font(.system(size: 14)).foregroundStyle(.gray)
            }
            Spacer(minLength: 0)
            ProfilePhotoAvatar(person: person, size: 64)
        }.padding(.horizontal, 20)
    }
    private var contacts: some View {
        VStack(alignment: .leading, spacing: 6) {
            contact("Instagram", symbol: "camera", value: person.instagram, url: socialURL(person.instagram, base: "https://www.instagram.com/"))
            contact("Snapchat", symbol: "bubble", value: person.snapchat, url: socialURL(person.snapchat, base: "https://www.snapchat.com/add/"))
            contact("Phone number", symbol: "phone", value: person.phoneNumber, url: phoneURL)
        }.padding(.horizontal, 20)
    }
    private func contact(_ title: String, symbol: String, value: String?, url: URL?) -> some View {
        let label = HStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 16)).frame(width: 18)
            Text(value ?? title).font(.system(size: 15)).lineLimit(1)
        }.frame(minHeight: 20).foregroundStyle(value == nil ? Color.gray : Color.black)
        return Group {
            if let url { Link(destination: url) { label }.accessibilityLabel("\(title): \(value ?? "")") }
            else { label }
        }.accessibilityIdentifier("profile.contact.\(title == "Phone number" ? "phone" : title.lowercased())")
    }
    private func socialURL(_ handle: String?, base: String) -> URL? {
        guard let handle, !handle.isEmpty else { return nil }
        let name = handle.trimmingCharacters(in: CharacterSet(charactersIn: "@"))
        return URL(string: base)?.appendingPathComponent(name)
    }
    private var phoneURL: URL? {
        guard let number = person.phoneNumber else { return nil }
        let digits = number.filter { $0.isNumber || $0 == "+" }
        return digits.isEmpty ? nil : URL(string: "tel:\(digits)")
    }
    private var actions: some View {
        HStack(spacing: 8) {
            ShareLink(item: profileURL(for: person)) {
                Text("Share Profile").font(.system(size: 15, weight: .semibold))
                    .frame(width: 184, height: 38)
                    .foregroundStyle(.black).overlay(Capsule().stroke(.black, lineWidth: 1)).contentShape(Capsule())
            }.buttonStyle(.plain).accessibilityIdentifier("profile.share")
            if isMe {
                Button { settings = true } label: {
                    Image(systemName: "gearshape").font(.system(size: 21)).frame(width: 64, height: 38)
                        .foregroundStyle(.black).overlay(Capsule().stroke(.black, lineWidth: 1)).contentShape(Capsule())
                }.buttonStyle(.plain).accessibilityLabel("Settings").accessibilityIdentifier("settings")
            }
        }.frame(maxWidth: .infinity).padding(.horizontal, 20)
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
