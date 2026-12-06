import SwiftUI

struct EventDetailView: View {
    let eventID: String
    @Environment(AppStore.self) private var store
    @State private var editing = false
    @State private var addingToCalendar = false
    @State private var source: SourceReference?
    @State private var failure: String?

    var body: some View {
        Group {
            if let event = store.event(eventID) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        hero(event)
                        attendance(event)
                        if !event.details.isEmpty { section("The plan") { Text(event.details).font(.body).lineSpacing(5) } }
                        Button { addingToCalendar = true } label: {
                            Label("Add to calendar", systemImage: "calendar.badge.plus").frame(maxWidth: .infinity)
                        }.buttonStyle(OutlineButtonStyle()).accessibilityIdentifier("event.calendar")
                        Text("Choose a calendar and confirm in the next screen. Your RSVP stays separate.")
                            .font(.caption).foregroundStyle(.secondary).padding(.top, -18)
                        attendees(event)
                        memories(event)
                        if let failure { Text(failure).font(.footnote).foregroundStyle(.red).accessibilityIdentifier("event.error") }
                    }.padding(22).padding(.bottom, 24)
                }.scrollIndicators(.hidden)
                    .toolbar {
                        if event.hostID == store.me.id {
                            ToolbarItem(placement: .topBarTrailing) { Button("Edit") { editing = true }.accessibilityIdentifier("event.edit") }
                        }
                    }
                    .sheet(isPresented: $editing) { EventEditorSheet(event: event).journalSheet() }
                    .sheet(isPresented: $addingToCalendar) { EventCalendarEditor(event: event) }
            } else {
                ContentUnavailableView("Event unavailable", systemImage: "calendar.badge.exclamationmark", description: Text("This event is missing or isn't shared with you."))
            }
        }.background(JournalStyle.background)
            .navigationTitle("The plan").navigationBarTitleDisplayMode(.inline)
            .accessibilityIdentifier("event.detail.\(eventID)")
            .sheet(item: $source) { SourceRecordingView(reference: $0).journalSheet() }
    }

    private func hero(_ event: TribeEvent) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Spacer()
                EventDateBadge(event: event)
            }
            Text(event.title).font(JournalStyle.heading(39)).tracking(-1).fixedSize(horizontal: false, vertical: true)
            Label(EventPresentation.timeRange(event), systemImage: "clock").font(.subheadline)
            if !event.placeName.isEmpty {
                Label(event.placeName, systemImage: "mappin.and.ellipse").font(.subheadline).fixedSize(horizontal: false, vertical: true)
            }
            if let host = store.person(event.hostID) {
                NavigationLink { PersonDetailView(personID: host.id) } label: {
                    HStack(spacing: 9) {
                        AvatarView(person: host, size: 30)
                        Text("Hosted by \(host.id == store.me.id ? "you" : host.name)").font(.caption)
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                    }
                }.buttonStyle(.plain).accessibilityIdentifier("event.host")
            }
        }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [Color.green.opacity(0.11), Color.orange.opacity(0.08), JournalStyle.surface], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 29))
    }

    private func attendance(_ event: TribeEvent) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text((event.endDate ?? event.startDate) < Date() ? "Were you there?" : "Will you be there?").font(.headline)
            HStack(spacing: 10) {
                attendanceButton("Going", symbol: "checkmark", selected: event.goingIDs.contains(store.me.id)) { respond(event.id, going: true) }
                attendanceButton("Not going", symbol: "xmark", selected: event.notGoingIDs.contains(store.me.id)) { respond(event.id, going: false) }
            }
            if event.goingIDs.contains(store.me.id) || event.notGoingIDs.contains(store.me.id) {
                Button("Clear my response") { respond(event.id, going: nil) }.font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("event.rsvp.clear")
            }
        }
    }

    private func attendanceButton(_ title: String, symbol: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 14)
                .background(selected ? Color.primary : JournalStyle.surface, in: RoundedRectangle(cornerRadius: 16))
                .foregroundStyle(selected ? JournalStyle.background : Color.primary)
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier(title == "Going" ? "event.rsvp.going" : "event.rsvp.notgoing")
    }

    private func respond(_ id: String, going: Bool?) {
        failure = store.setAttendance(eventID: id, going: going) ? nil : store.errorMessage ?? "Couldn't save your response. Try again."
    }

    private func attendees(_ event: TribeEvent) -> some View {
        let permitted = Set(store.friends.map(\.id)).union([store.me.id, event.hostID])
        let people = event.goingIDs.sorted().filter { permitted.contains($0) }.compactMap { store.person($0) }
        return section("Who's going · \(event.goingIDs.count)") {
            if people.isEmpty {
                Text("Be the first to say you'll be there.").font(.subheadline).foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 14)], spacing: 18) {
                    ForEach(people) { person in
                        NavigationLink { PersonDetailView(personID: person.id) } label: {
                            VStack(spacing: 7) {
                                AvatarView(person: person, size: 48)
                                Text(person.id == store.me.id ? "You" : person.name).font(.caption).lineLimit(2).multilineTextAlignment(.center)
                            }.frame(maxWidth: .infinity, minHeight: 82)
                        }.buttonStyle(.plain).accessibilityIdentifier("event.attendee.\(person.id)")
                    }
                }
            }
        }
    }

    private func memories(_ event: TribeEvent) -> some View {
        let posts = store.eventPosts(event.id)
        return section("The story of this day") {
            if posts.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "photo.on.rectangle.angled").font(.system(size: 27, weight: .light)).padding(.bottom, 5)
                    Text("A plan becomes a memory.").font(JournalStyle.heading(25))
                    Text("Tag a post to this event when you share it. The moments you're allowed to see will collect here.")
                        .font(.subheadline).foregroundStyle(.secondary).lineSpacing(3)
                }.padding(22).frame(maxWidth: .infinity, alignment: .leading).background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 22))
            } else {
                VStack(spacing: 12) {
                    ForEach(posts) { post in
                        Button { source = SourceReference(postID: post.id) } label: {
                            HStack(spacing: 14) {
                                MediaThumbnail(photo: post).frame(width: 60, height: 76).clipped().clipShape(RoundedRectangle(cornerRadius: 12))
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(store.person(post.ownerID)?.name ?? "A shared moment").font(.subheadline.weight(.semibold))
                                    Text(post.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "arrow.up.right").font(.caption)
                            }.padding(12).background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 19))
                        }.buttonStyle(.plain).accessibilityIdentifier("event.post.\(post.id)")
                    }
                }
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            content()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Embed directly in a Home feed page. It uses the surrounding NavigationStack
/// and the shared store, so the detail is the same object as the Events tab.
struct EventFeedCard: View {
    let event: TribeEvent
    @Environment(AppStore.self) private var store
    @State private var failure: String?

    var body: some View {
        VStack(spacing: 0) {
            NavigationLink { EventDetailView(eventID: event.id) } label: {
                HStack(spacing: 11) {
                    if let host = store.person(event.hostID) {
                        AvatarView(person: host, size: 42)
                        Text(host.name).font(.subheadline.weight(.medium))
                    } else {
                        Image(systemName: "person.crop.circle").font(.system(size: 36, weight: .light))
                    }
                    Spacer()
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.bottom, 15)
                .accessibilityLabel("Open \(event.title)")
                .accessibilityIdentifier("event.feed.profile.\(event.id)")
            NavigationLink { EventDetailView(eventID: event.id) } label: {
                VStack(alignment: .leading, spacing: 23) {
                    HStack { EventDateBadge(event: event); Spacer() }
                    Spacer(minLength: 5)
                    Text(event.title).font(JournalStyle.heading(42)).tracking(-1.1).fixedSize(horizontal: false, vertical: true)
                    Text(event.details).font(.body).foregroundStyle(.secondary).lineLimit(5).lineSpacing(4)
                    Spacer(minLength: 5)
                    VStack(alignment: .leading, spacing: 11) {
                        Label(EventPresentation.dateLine(event), systemImage: "clock")
                        if !event.placeName.isEmpty { Label(event.placeName, systemImage: "mappin.and.ellipse") }
                    }.font(.subheadline)
                    HStack { EventAttendeePreview(event: event); Spacer(); Image(systemName: "arrow.up.right").font(.subheadline) }
                }.padding(25).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .background(LinearGradient(colors: [Color.green.opacity(0.13), Color.orange.opacity(0.09), JournalStyle.surface], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 30))
            }.buttonStyle(.plain).accessibilityIdentifier("event.feed.open.\(event.id)")
            Button {
                let going = !event.goingIDs.contains(store.me.id)
                failure = store.setAttendance(eventID: event.id, going: going ? true : nil) ? nil : store.errorMessage ?? "Couldn't save your response."
            } label: {
                Label(event.goingIDs.contains(store.me.id) ? "You're going" : "I'm in", systemImage: event.goingIDs.contains(store.me.id) ? "checkmark.circle.fill" : "plus.circle")
                    .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 16)
                    .background(Color.primary, in: Capsule()).foregroundStyle(JournalStyle.background)
            }.buttonStyle(.plain).accessibilityIdentifier("event.feed.rsvp.\(event.id)").padding(.top, 16)
            if let failure { Text(failure).font(.caption).foregroundStyle(.red).padding(.top, 8) }
        }.padding(.horizontal, 20).padding(.vertical, 14)

    }
}
