import SwiftUI

struct ProfileView: View {
    let personID: String
    var suppliedPerson: Person? = nil
    @Environment(AppStore.self) private var store
    @State private var settings = false
    @State private var managingTribes = false
    @State private var portrait: UIImage?
    @State private var portraitReady = false
    @State private var portraitRevision = ""
    @State private var bookColorIndex = 0
    @State private var readingTimeline = false
    private var coverColors: [UIColor] { BookCoverPalette.colors }

    private var person: Person { store.person(personID) ?? suppliedPerson ?? store.me }
    private var isMe: Bool { personID == store.me.id }
    private var isFriend: Bool { store.state.seed.friendIDs.contains(personID) || FriendCircles.sampleSeed(personID) != nil }

    var body: some View {
        Group {
            if portraitReady { bookStage }
            else { ProgressView("Preparing your edition…").frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 10) {
                Menu {
                    ForEach(Array(["Stone", "Sage", "Dusk blue", "Terracotta"].enumerated()), id: \.offset) { index, name in
                        Button(name) {
                            bookColorIndex = index
                            UserDefaults.standard.set(index, forKey: "book.cover.\(personID)")
                        }
                    }
                } label: { Image(systemName: "paintpalette").frame(width: 40, height: 40).background(.regularMaterial, in: Circle()) }
                    .accessibilityLabel("Book leather color").accessibilityIdentifier("book.color")
                if isMe {
                    CircleIconButton(symbol: "gearshape", label: "Settings", size: 40) { settings = true }.accessibilityIdentifier("settings")
                }
            }.padding(.trailing, 18).padding(.top, 10)
        }
        .task(id: person.avatar) {
            let filename = person.avatar
            let next = await PortraitThumbnailCache.shared.image(filename, pixels: 512)
            guard !Task.isCancelled else { return }
            portrait = next; portraitRevision = filename; portraitReady = true
        }
        .onAppear { bookColorIndex = UserDefaults.standard.integer(forKey: "book.cover.\(personID)") }
        .sheet(isPresented: $settings) { SettingsSheet().journalSheet() }
        .sheet(isPresented: $managingTribes) { TribeMembershipSheet(personID: personID).journalSheet() }
    }

    private var bookStage: some View {
        TribeBookStage(person: .init(id: person.id, name: person.name, photo: portrait,
                                    coverColor: coverColors[min(coverColors.count-1, max(0, bookColorIndex))],
                                    photoRevision: portraitRevision), hapticsEnabled: store.state.hapticsEnabled) {
            VStack(spacing: 12) {
                ProfileIdentityHeader(person: person, isOwner: isMe).padding(.horizontal, 22)
                if !isMe { profileActions.padding(.horizontal, 22) }
                Picker("Profile section", selection: $readingTimeline) {
                    Text("Book").tag(false)
                    Text("Timeline").tag(true)
                }.pickerStyle(.segmented).padding(.horizontal, 22)
                if readingTimeline {
                    ScrollView { ProfileLifeTimeline(personID: personID).padding(22) }
                } else { JournalBookView(personID: personID, suppliedPerson: suppliedPerson) }
            }
        }
    }

    private var profileActions: some View {
        HStack(spacing: 12) {
            if !isMe {
                if store.person(personID) != nil {
                    NavigationLink { ConversationView(personID: personID) } label: {
                        Label("Message", systemImage: "bubble.left").frame(maxWidth: .infinity)
                    }.buttonStyle(OutlineButtonStyle()).accessibilityIdentifier("profile.message")
                }
                if isFriend {
                    Button { managingTribes = true } label: {
                        Label("Manage tribes", systemImage: "person.2").frame(maxWidth: .infinity)
                    }.buttonStyle(OutlineButtonStyle()).accessibilityIdentifier("profile.tribes")
                }
            }
        }.font(.system(size: 14, weight: .medium))
    }

}

struct PersonDetailView: View {
    let personID: String
    var body: some View {
        ProfileView(personID: personID)
            .navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
    }
}

struct RecapsSheet: View {
    let personID: String
    @Environment(AppStore.self) private var store
    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Recaps")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(months, id: \.self) { month in
                        let photos = monthPhotos(month)
                        if let cover = photos.last {
                            Group {
                                VStack(alignment: .leading, spacing: 10) {
                                    MediaThumbnail(photo: cover).frame(height: 230).clipped()
                                        .clipShape(RoundedRectangle(cornerRadius: 22))
                                    HStack {
                                        Text(month.formatted(.dateTime.month(.wide).year())).font(JournalStyle.heading(28))
                                        Spacer()
                                        Text("\(photos.count) memories").font(.system(size: 13)).foregroundStyle(.secondary)
                                    }
                                }
                            }.buttonStyle(.plain)
                        }
                    }
                    if months.isEmpty {
                        ContentUnavailableView("Your first recap is ahead", systemImage: "book",
                                               description: Text("Add some photos to begin your story."))
                    }
                }.padding(16)
            }
        }
    }
    private var months: [Date] {
        Set(store.photos(for: personID).compactMap { JournalCalendar.calendar.dateInterval(of: .month, for: $0.date)?.start })
            .sorted(by: >)
    }
    private func monthPhotos(_ start: Date) -> [JournalPhoto] {
        store.photos(for: personID).filter { JournalCalendar.calendar.isDate($0.date, equalTo: start, toGranularity: .month) }
    }
}

