import SwiftUI

struct EventsView: View {
    @Environment(AppStore.self) private var store
    @State private var section = EventSection.available
    @State private var creating = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                Spacer(minLength: 10)
                CircleIconButton(symbol: "plus", label: "New event", filled: true) { creating = true }
                    .accessibilityIdentifier("events.new")
            }.padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 12)
            Picker("Events", selection: $section) {
                ForEach(EventSection.allCases) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).padding(.horizontal, 20).padding(.bottom, 16)
                .accessibilityIdentifier("events.section")
            TimelineView(.periodic(from: .now, by: 60)) { context in
                let events = section.events(from: store.visibleEvents, viewerID: store.me.id, now: context.date)
                ScrollView {
                    LazyVStack(spacing: 16) {
                        if events.isEmpty { emptyState }
                        ForEach(events) { event in
                            NavigationLink { EventDetailView(eventID: event.id) } label: {
                                EventListCard(event: event)
                            }.buttonStyle(.plain).accessibilityIdentifier("events.open.\(event.id)")
                        }
                    }.padding(.horizontal, 20).padding(.bottom, 28)
                }.scrollIndicators(.hidden)
                    .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: section)
            }
        }.background(JournalStyle.background)

            .sheet(isPresented: $creating) { EventEditorSheet().journalSheet() }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Text("No events yet")
                .font(JournalStyle.heading(25)).multilineTextAlignment(.center)
            if section != .past { Button("New event") { creating = true }.buttonStyle(OutlineButtonStyle()) }
        }.padding(28).frame(maxWidth: .infinity).padding(.top, 30)
    }
}

private struct EventListCard: View {
    let event: TribeEvent
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 14) {
                EventDateBadge(event: event)
                VStack(alignment: .leading, spacing: 6) {
                    Text(event.title).font(JournalStyle.heading(25)).tracking(-0.4).multilineTextAlignment(.leading)
                    Text(EventPresentation.dateLine(event)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right").font(.subheadline).foregroundStyle(.secondary).padding(.top, 3)
            }
            if !event.placeName.isEmpty {
                Label(event.placeName, systemImage: "mappin.and.ellipse").font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            HStack {
                EventAttendeePreview(event: event)
                Spacer()
                if event.goingIDs.contains(store.me.id) {
                    Label("Going", systemImage: "checkmark.circle.fill").font(.caption.weight(.semibold)).foregroundStyle(Color(red: 0.24, green: 0.42, blue: 0.32))
                }
            }
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 26))
    }
}

struct EventDateBadge: View {
    let event: TribeEvent
    private var zone: TimeZone { TimeZone(identifier: event.timeZoneID) ?? .current }
    var body: some View {
        VStack(spacing: 2) {
            Text(event.startDate.formatted(Date.FormatStyle(timeZone: zone).month(.abbreviated))).font(.system(size: 10, weight: .bold)).textCase(.uppercase).tracking(1)
            Text(event.startDate.formatted(Date.FormatStyle(timeZone: zone).day())).font(.system(size: 29, weight: .light, design: .serif))
        }.frame(width: 57, height: 64)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 15))
            .accessibilityElement(children: .ignore).accessibilityLabel(event.startDate.formatted(Date.FormatStyle(date: .complete, time: .omitted, timeZone: zone)))
    }
}

struct EventAttendeePreview: View {
    let event: TribeEvent
    @Environment(AppStore.self) private var store
    private var people: [Person] {
        let permitted = Set(store.friends.map(\.id)).union([store.me.id, event.hostID])
        return event.goingIDs.sorted().filter { permitted.contains($0) }.compactMap { store.person($0) }
    }
    var body: some View {
        HStack(spacing: 7) {
            HStack(spacing: -7) {
                ForEach(Array(people.prefix(3))) { person in
                    AvatarView(person: person, size: 26).overlay(Circle().stroke(JournalStyle.surface, lineWidth: 2))
                }
            }.accessibilityHidden(true)
            Text(people.isEmpty ? "Be the first to go" : people.prefix(2).map { $0.id == store.me.id ? "You" : $0.name.components(separatedBy: " ").first ?? $0.name }.joined(separator: ", ") + (people.count > 2 ? " + \(people.count - 2)" : ""))
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}
