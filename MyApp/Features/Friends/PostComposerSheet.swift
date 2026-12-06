import SwiftUI

/// Capture only creates a draft. This drawer is the single explicit publication
/// decision for journal capture, question answers and recorded event proposals.
struct PostComposerSheet: View {
    let draft: PublicationDraft
    var onPublished: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var choices = ComposerChoices()
    @State private var initialized = false
    @State private var finished = false
    @State private var publishing = false
    @State private var draftRetained = false
    @State private var discardConfirmation = false
    @State private var failure: String?

    private var audience: PublicationAudience {
        store.tribes.resolvedAudience(mainTierID: choices.mainEnabled ? choices.mainTierID : nil, groupIDs: choices.groupIDs)
    }
    private var tiers: [FriendCircle] { store.tribes.mainTribes }
    private var tierIndex: Binding<Double> {
        Binding(get: { Double(tiers.firstIndex(where: { $0.id == choices.mainTierID }) ?? max(0, tiers.count - 1)) },
                set: { value in if tiers.indices.contains(Int(value.rounded())) { choices.mainTierID = tiers[Int(value.rounded())].id } })
    }
    private var valid: Bool {
        !draft.items.isEmpty && (choices.purpose != .eventProposal ||
            (!choices.eventTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (!choices.hasEnd || choices.eventEnd > choices.eventStart)))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let question = draft.questionText {
                        Label("Your answer", systemImage: "sparkles").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text(question).font(JournalStyle.heading(26)).fixedSize(horizontal: false, vertical: true)
                    }
                    preview
                    purposePicker
                    audiencePicker
                    if choices.purpose == .eventProposal { eventEditor }
                    else if !store.visibleEvents.isEmpty { eventTag }
                    bookAndDiscovery
                    if let failure { Text(failure).font(.footnote).foregroundStyle(.red).accessibilityIdentifier("composer.error") }
                    Text("Your recording stays a draft until you choose to share or save.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("Discard this draft", role: .destructive) { discardConfirmation = true }
                        .font(.footnote).frame(maxWidth: .infinity).padding(.bottom, 12)
                }.padding(.horizontal, 22).padding(.top, 8).padding(.bottom, 20)
            }.scrollIndicators(.hidden)
            commitBar
        }.background(JournalStyle.background)
            .presentationDetents([.large]).presentationDragIndicator(.visible).presentationCornerRadius(32)
            .interactiveDismissDisabled(publishing || !draftRetained)
            .onAppear(perform: initialize)
            .onChange(of: choices) { _, _ in if initialized && !finished { retainChoices() } }
            .onDisappear { if !finished { retainChoices() } }
            .confirmationDialog("Discard this draft?", isPresented: $discardConfirmation, titleVisibility: .visible) {
                Button("Discard draft", role: .destructive) {
                    if store.discardDraft(draft.id) { finished = true; ComposerChoices.remove(draftID: draft.id); dismiss() }
                    else { failure = store.errorMessage ?? "Couldn't discard the draft. Please try again." }
                }
                Button("Keep draft", role: .cancel) { }
            } message: { Text("The draft will be removed from your list. Original media is preserved.") }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Make it yours").font(JournalStyle.heading(31)).tracking(-0.7)
                Text("Choose what to share, and with whom.").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                retainChoices()
                if store.saveDraft(draft) { draftRetained = true; dismiss() }
                else { failure = store.errorMessage ?? "Couldn't keep your draft. Please try again." }
            } label: { Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).frame(width: 42, height: 42).background(JournalStyle.field, in: Circle()) }
                .buttonStyle(.plain).accessibilityLabel("Keep draft and close").accessibilityIdentifier("composer.close")
        }.padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 16)
    }

    @ViewBuilder private var preview: some View {
        if let item = draft.items.first {
            let photo = JournalPhoto(id: item.id, ownerID: store.me.id, filename: item.filename, date: item.date, location: "", kind: item.kind)
            HStack(spacing: 14) {
                MediaThumbnail(photo: photo).frame(width: 72, height: 86).clipped().clipShape(RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 5) {
                    Text(draft.items.count > 1 ? "\(draft.items.count) items ready" : "Your \(item.kind == .audio ? "recording" : item.kind == .video ? "video" : "post") is ready")
                        .font(.subheadline.weight(.semibold))
                    Text(item.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                    Label(draftRetained ? "Saved as a draft" : "Draft ready", systemImage: draftRetained ? "checkmark.circle" : "doc")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }.padding(14).background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 22))
        }
    }

    private var purposePicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("What is this?")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { ForEach(PostPurpose.allCases) { purpose in purposeButton(purpose) } }
                VStack(spacing: 8) { ForEach(PostPurpose.allCases) { purpose in purposeButton(purpose) } }
            }
        }
    }

    private func purposeButton(_ purpose: PostPurpose) -> some View {
        Button { choices.purpose = purpose } label: {
            Text(purpose.title).font(.system(size: 13, weight: .semibold)).fixedSize(horizontal: true, vertical: false)
                .frame(maxWidth: .infinity).padding(.horizontal, 12).padding(.vertical, 14)
                .background(choices.purpose == purpose ? Color.primary : JournalStyle.field, in: RoundedRectangle(cornerRadius: 14))
                .foregroundStyle(choices.purpose == purpose ? JournalStyle.background : Color.primary)
        }.buttonStyle(.plain).accessibilityAddTraits(choices.purpose == purpose ? .isSelected : [])
            .accessibilityIdentifier("composer.purpose.\(purpose.rawValue)")
    }

    private var audiencePicker: some View {
        VStack(alignment: .leading, spacing: 18) {
            sectionTitle("Who gets to see it?")
            VStack(alignment: .leading, spacing: 14) {
                Toggle("Main tribe", isOn: $choices.mainEnabled).font(.subheadline.weight(.semibold)).accessibilityIdentifier("composer.main.enabled")
                if choices.mainEnabled && !tiers.isEmpty {
                    Text(tiers.first(where: { $0.id == choices.mainTierID })?.name ?? tiers.last?.name ?? "Main tribe")
                        .font(JournalStyle.heading(25))
                    if tiers.count > 1 {
                        Slider(value: tierIndex, in: 0...Double(tiers.count - 1), step: 1)
                            .tint(.primary).accessibilityLabel("Main tribe sharing level")
                            .accessibilityValue(tiers.first(where: { $0.id == choices.mainTierID })?.name ?? "")
                            .accessibilityIdentifier("composer.main.slider")
                    }
                    HStack(alignment: .top) {
                        ForEach(tiers) { tier in
                            Button { choices.mainTierID = tier.id } label: {
                                Text(tier.name).font(.caption).multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 36)
                                    .foregroundStyle(tier.id == choices.mainTierID ? .primary : .secondary)
                            }.buttonStyle(.plain).accessibilityAddTraits(tier.id == choices.mainTierID ? .isSelected : [])
                        }
                    }
                    Text("Includes this level and everyone closer.").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Main tribe is off. Only the groups you select below will see this.").font(.caption).foregroundStyle(.secondary)
                }
            }.padding(17).background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 22))
            if !store.tribes.groups.isEmpty {
                Text("Add independent groups").font(.subheadline.weight(.medium))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 10)], spacing: 10) {
                    ForEach(store.tribes.groups) { group in
                        let selected = choices.groupIDs.contains(group.id)
                        Button {
                            if selected { choices.groupIDs.remove(group.id) } else { choices.groupIDs.insert(group.id) }
                        } label: {
                            HStack(spacing: 9) {
                                Image(systemName: selected ? "checkmark.square.fill" : "square").font(.system(size: 21))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(group.name).font(.subheadline.weight(.semibold)).lineLimit(2)
                                    Text("\(group.memberIDs.count) people").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }.frame(maxWidth: .infinity, minHeight: 60).padding(12)
                                .background(JournalStyle.field, in: RoundedRectangle(cornerRadius: 16))
                                .overlay(RoundedRectangle(cornerRadius: 16).stroke(.primary.opacity(selected ? 0.75 : 0), lineWidth: 1.5))
                        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                            .accessibilityIdentifier("composer.group.\(group.id)")
                    }
                }
            }
            Label(audience.isPrivate ? "Only you" : "\(audience.recipientIDs.count) people, plus you", systemImage: audience.isPrivate ? "lock" : "person.2")
                .font(.subheadline.weight(.semibold)).accessibilityIdentifier("composer.audience.summary")
        }
    }

    private var eventEditor: some View {
        VStack(alignment: .leading, spacing: 13) {
            sectionTitle("Propose an event")
            TextField("Event title", text: $choices.eventTitle).textFieldStyle(.roundedBorder).accessibilityIdentifier("composer.event.title")
            TextField("Where?", text: $choices.eventPlace).textFieldStyle(.roundedBorder)
            TextField("Details", text: $choices.eventDetails, axis: .vertical).lineLimit(3...6).textFieldStyle(.roundedBorder)
            DatePicker("Starts", selection: $choices.eventStart)
            Toggle("Add end time", isOn: $choices.hasEnd)
            if choices.hasEnd { DatePicker("Ends", selection: $choices.eventEnd, in: choices.eventStart...) }
            Text("The event uses the same audience as this post.").font(.caption).foregroundStyle(.secondary)
        }.padding(17).background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 22))
    }

    private var eventTag: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Part of an event?")
            Picker("Tag an event", selection: $choices.eventID) {
                Text("No event").tag("")
                ForEach(store.visibleEvents) { event in Text(event.title).tag(event.id) }
            }.pickerStyle(.menu).accessibilityIdentifier("composer.event.tag")
            Text("Tagging an event keeps this post's audience unchanged.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var bookAndDiscovery: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Where else can this belong?")
            Toggle("Include in my book", isOn: $choices.includeInBook).accessibilityIdentifier("composer.book.include")
            if choices.includeInBook && !audience.isPrivate {
                Toggle("Include in their view of my book", isOn: $choices.sharedBook).accessibilityIdentifier("composer.book.shared")
                Text(choices.sharedBook ? "Only the same people who can see this post can read it in your book." : "This source is for your own book only.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Toggle("Let Discovery learn from this", isOn: $choices.discoveryEligible).accessibilityIdentifier("composer.discovery")
            Text("Discovery use is separate from posting. Leave it off to keep this out of your Discovery profile.")
                .font(.caption).foregroundStyle(.secondary)
        }.font(.subheadline).padding(17).background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 22))
    }

    private var commitBar: some View {
        Button(action: publish) {
            HStack(spacing: 10) {
                Image(systemName: audience.isPrivate ? "lock.fill" : "paperplane.fill")
                Text(audience.isPrivate ? "Save privately" : choices.purpose == .eventProposal ? "Share event" : "Share post").fontWeight(.semibold)
            }.frame(maxWidth: .infinity).frame(minHeight: 52)
                .background(Color.primary, in: RoundedRectangle(cornerRadius: 18)).foregroundStyle(JournalStyle.background)
        }.buttonStyle(.plain).disabled(!valid || publishing).opacity(valid ? 1 : 0.45)
            .accessibilityIdentifier("composer.publish").padding(.horizontal, 22).padding(.vertical, 12)
            .background(JournalStyle.background.shadow(color: .black.opacity(0.04), radius: 8, y: -4))
    }

    private func sectionTitle(_ title: String) -> some View { Text(title).font(.system(size: 16, weight: .semibold)).accessibilityAddTraits(.isHeader) }

    private func initialize() {
        guard !initialized else { return }
        store.tribes.reconcile(friendIDs: store.friends.map(\.id))
        if let saved = ComposerChoices.load(draftID: draft.id) { choices = saved }
        else {
            choices.purpose = draft.purpose
            choices.mainEnabled = draft.questionID == nil
            choices.mainTierID = tiers.last?.id
            choices.sharedBook = draft.questionID == nil
        }
        if !tiers.contains(where: { $0.id == choices.mainTierID }) { choices.mainTierID = tiers.last?.id }
        choices.groupIDs.formIntersection(Set(store.tribes.groups.map(\.id)))
        initialized = true
        draftRetained = store.saveDraft(draft)
        if !draftRetained { failure = store.errorMessage ?? "Couldn't save your draft. Please keep this screen open and try again." }
        retainChoices()
    }

    private func retainChoices() {
        do { try choices.save(draftID: draft.id) }
        catch { failure = "Couldn't keep your sharing choices. Your recording is still a draft." }
    }

    private func publish() {
        guard valid, !publishing else { return }
        publishing = true
        var options = PublicationOptions(purpose: choices.purpose, audience: audience,
            eventID: choices.eventID.isEmpty ? nil : choices.eventID,
            includeInBook: choices.includeInBook,
            bookRecipientIDs: choices.includeInBook && choices.sharedBook ? audience.recipientIDs : [],
            discoveryEligible: choices.discoveryEligible)
        if choices.purpose == .eventProposal {
            options.eventID = nil
            options.newEvent = TribeEvent(id: "event-\(draft.id)", hostID: store.me.id,
                title: choices.eventTitle.trimmingCharacters(in: .whitespacesAndNewlines), details: choices.eventDetails,
                placeName: choices.eventPlace, startDate: choices.eventStart,
                endDate: choices.hasEnd ? choices.eventEnd : nil, audience: audience, goingIDs: [store.me.id])
        }
        if store.publish(draft: draft, options: options) {
            finished = true; ComposerChoices.remove(draftID: draft.id); onPublished(); dismiss()
        } else { failure = store.errorMessage ?? "Couldn't save this post. Your draft is still here." }
        publishing = false
    }
}

private struct ComposerChoices: Codable, Hashable {
    var purpose: PostPurpose = .dailyReflection
    var mainEnabled = true
    var mainTierID: String? = nil
    var groupIDs: Set<String> = []
    var eventID = ""
    var eventTitle = ""
    var eventPlace = ""
    var eventDetails = ""
    var eventStart = Date().addingTimeInterval(86_400)
    var eventEnd = Date().addingTimeInterval(90_000)
    var hasEnd = false
    var includeInBook = true
    var sharedBook = true
    var discoveryEligible = false

    private static func url(draftID: String) -> URL {
        // IDs are generated locally; keep the storage filename bounded even for a malformed imported draft.
        let safeID = draftID.filter { $0.isLetter || $0.isNumber || $0 == "-" }.prefix(100)
        return URL.applicationSupportDirectory.appending(path: "Retro/ComposerDrafts", directoryHint: .isDirectory)
            .appending(path: "\(safeID).json")
    }
    static func load(draftID: String) -> Self? {
        guard let data = try? Data(contentsOf: url(draftID: draftID)) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
    func save(draftID: String) throws {
        let file = Self.url(draftID: draftID)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
    }
    static func remove(draftID: String) { try? FileManager.default.removeItem(at: url(draftID: draftID)) }
}
