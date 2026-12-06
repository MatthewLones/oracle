import SwiftUI

struct EventEditorSheet: View {
    var event: TribeEvent? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var details = ""
    @State private var placeName = ""
    @State private var startDate = Date().addingTimeInterval(86_400)
    @State private var endDate = Date().addingTimeInterval(90_000)
    @State private var hasEnd = true
    @State private var timeZoneID = TimeZone.current.identifier
    @State private var mainEnabled = true
    @State private var mainTierID: String?
    @State private var groupIDs: Set<String> = []
    @State private var initialized = false
    @State private var failure: String?
    @State private var discardConfirmation = false
    @State private var saving = false
    @State private var audienceChanged = false

    private var audience: PublicationAudience {
        // Editing a title must not broaden an old snapshot when tribe
        // membership changed since the invitation was created.
        if let event, !audienceChanged { return event.audience }
        return store.tribes.resolvedAudience(mainTierID: mainEnabled ? mainTierID : nil, groupIDs: groupIDs)
    }
    private var valid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (!hasEnd || endDate > startDate)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(event == nil ? "Give your people a reason to get together." : "A good plan can change.")
                            .font(JournalStyle.heading(28)).tracking(-0.5)
                        Text("A walk, a meal, a little adventure.").font(.subheadline).foregroundStyle(.secondary)
                    }.padding(.vertical, 10).listRowBackground(Color.clear)
                }
                Section("The plan") {
                    TextField("Event title", text: $title).accessibilityIdentifier("event.editor.title")
                    TextField("Place or address", text: $placeName).accessibilityIdentifier("event.editor.place")
                    TextField("What do you have in mind?", text: $details, axis: .vertical).lineLimit(4...9)
                        .accessibilityIdentifier("event.editor.details")
                }
                Section("When") {
                    DatePicker("Starts", selection: $startDate).accessibilityIdentifier("event.editor.starts")
                    Toggle("Add end time", isOn: $hasEnd)
                    if hasEnd { DatePicker("Ends", selection: $endDate, in: startDate...).accessibilityIdentifier("event.editor.ends") }
                    Picker("Time zone", selection: $timeZoneID) {
                        ForEach(TimeZone.knownTimeZoneIdentifiers, id: \.self) { identifier in
                            Text(identifier.replacingOccurrences(of: "_", with: " ")).tag(identifier)
                        }
                    }.pickerStyle(.navigationLink)
                }
                Section {
                    Toggle("Invite my main tribe", isOn: Binding(get: { mainEnabled }, set: { mainEnabled = $0; audienceChanged = true }))
                        .accessibilityIdentifier("event.editor.main")
                    if mainEnabled && !store.tribes.mainTribes.isEmpty {
                        Picker("Through", selection: Binding(get: { mainTierID }, set: { mainTierID = $0; audienceChanged = true })) {
                            ForEach(store.tribes.mainTribes) { tribe in Text(tribe.name).tag(Optional(tribe.id)) }
                        }
                        Text("Includes this level and everyone closer.").font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(store.tribes.groups) { group in
                        Toggle(isOn: Binding(get: { groupIDs.contains(group.id) }, set: { include in
                            if include { groupIDs.insert(group.id) } else { groupIDs.remove(group.id) }
                            audienceChanged = true
                        })) {
                            Label(group.name, systemImage: groupIDs.contains(group.id) ? "checkmark.square.fill" : "square")
                        }.accessibilityIdentifier("event.editor.group.\(group.id)")
                    }
                    Label(audience.isPrivate ? "Only you" : "\(audience.recipientIDs.count) people, plus you", systemImage: audience.isPrivate ? "lock" : "person.2")
                        .font(.subheadline.weight(.semibold)).accessibilityIdentifier("event.editor.audience")
                } header: { Text("Who is invited?") } footer: {
                    Text(event == nil ? "Independent groups add only their members. Leaving every audience off saves a private event." : "The original invitation stays unchanged until you change an audience control. A new selection uses your tribes' current membership.")
                }
                if let failure { Section { Text(failure).font(.footnote).foregroundStyle(.red).accessibilityIdentifier("event.editor.error") } }
            }.scrollDismissesKeyboard(.immediately)
                .navigationTitle(event == nil ? "New event" : "Edit event").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button("Cancel") { discardConfirmation = true }.disabled(saving) }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(audience.isPrivate ? "Save" : event == nil ? "Invite" : "Save", action: save)
                            .fontWeight(.semibold).disabled(!valid || saving).accessibilityIdentifier("event.editor.save")
                    }
                }
                .interactiveDismissDisabled()
                .confirmationDialog("Discard this event draft?", isPresented: $discardConfirmation, titleVisibility: .visible) {
                    Button("Discard draft", role: .destructive) { dismiss() }
                    Button("Keep editing", role: .cancel) { }
                } message: { Text("Your existing events and recordings won't change.") }
                .onAppear(perform: initialize)
                .onChange(of: startDate) { _, value in if endDate <= value { endDate = value.addingTimeInterval(3600) } }
        }
    }

    private func initialize() {
        guard !initialized else { return }
        store.tribes.reconcile(friendIDs: store.friends.map(\.id))
        if let event {
            title = event.title; details = event.details; placeName = event.placeName
            startDate = event.startDate; endDate = event.endDate ?? event.startDate.addingTimeInterval(3600)
            hasEnd = event.endDate != nil; timeZoneID = event.timeZoneID
            mainEnabled = event.audience.mainTierID != nil
            mainTierID = event.audience.mainTierID
            groupIDs = event.audience.groupIDs
        } else {
            mainTierID = store.tribes.mainTribes.last?.id
            mainEnabled = mainTierID != nil
        }
        if !store.tribes.mainTribes.contains(where: { $0.id == mainTierID }) {
            mainTierID = store.tribes.mainTribes.last?.id
            if mainTierID == nil { mainEnabled = false }
        }
        groupIDs.formIntersection(Set(store.tribes.groups.map(\.id)))
        initialized = true
    }

    private func save() {
        guard valid, !saving else { return }
        saving = true
        var updated = event ?? TribeEvent(hostID: store.me.id, title: title, startDate: startDate)
        updated.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.details = details.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.placeName = placeName.trimmingCharacters(in: .whitespacesAndNewlines)
        if event?.placeName != updated.placeName { updated.latitude = nil; updated.longitude = nil }
        updated.startDate = startDate; updated.endDate = hasEnd ? endDate : nil
        updated.timeZoneID = timeZoneID; updated.audience = audience
        if event == nil { updated.goingIDs.insert(store.me.id) }
        if store.saveEvent(updated) { dismiss() }
        else { failure = store.errorMessage ?? "Couldn't save this event. Your draft is still here." }
        saving = false
    }
}
