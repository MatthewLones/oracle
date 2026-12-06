import Foundation

extension AppStore {
    func postContext(for postID: String) -> PostContext? { state.tribe.posts[postID] }

    func canView(_ photo: JournalPhoto, viewerID: String? = nil) -> Bool {
        guard let context = postContext(for: photo.id) else {
            // Legacy posts predate audience metadata. A newer publication
            // with unreadable metadata must fail closed for other viewers.
            return photo.ownerID == (viewerID ?? me.id)
                || (!photo.id.hasPrefix("publication-") && !photo.id.hasPrefix("oracle-call-"))
        }
        return context.audience.permits(ownerID: photo.ownerID, viewerID: viewerID ?? me.id)
    }

    func bookPhotos(for personID: String, viewerID: String? = nil) -> [JournalPhoto] {
        let viewer = viewerID ?? me.id
        return state.seed.photos.filter { photo in
            guard photo.ownerID == personID, canView(photo, viewerID: viewer) else { return false }
            guard let context = postContext(for: photo.id) else { return true }
            return context.includeInBook && (viewer == personID || context.bookRecipientIDs.contains(viewer))
        }.sorted { $0.date < $1.date }
    }

    func hasDailyReflection(on date: Date) -> Bool {
        state.seed.photos.contains { photo in
            photo.ownerID == me.id && JournalCalendar.calendar.isDate(photo.date, inSameDayAs: date)
                && (postContext(for: photo.id).map { $0.purpose == .dailyReflection } ?? photo.isReflection)
        }
    }

    @discardableResult
    func saveDraft(_ draft: PublicationDraft) -> Bool {
        guard !draft.items.isEmpty else { return false }
        var candidate = state
        candidate.tribe.drafts.removeAll { $0.id == draft.id }
        candidate.tribe.drafts.append(draft)
        return commitState(candidate)
    }

    @discardableResult
    func discardDraft(_ id: String) -> Bool {
        var candidate = state
        candidate.tribe.drafts.removeAll { $0.id == id }
        return commitState(candidate) // Media originals are deliberately retained.
    }

    @discardableResult
    func publish(draft: PublicationDraft, options: PublicationOptions) -> Bool {
        // A stable draft ID also supplies stable publication IDs, so repeated
        // callbacks cannot publish twice even after an app restart.
        let ids = draft.items.enumerated().map { "publication-\(draft.id)-\($0.offset)" }
        if !ids.isEmpty && ids.allSatisfy({ photo($0) != nil }) { return true }
        guard !draft.items.isEmpty,
              draft.items.allSatisfy({ MediaLibrary.shared.url(for: $0.filename) != nil }) else {
            errorMessage = "This draft's media is unavailable. Your recording has not been published."
            return false
        }
        var candidate = state
        var eventID = options.eventID
        if options.purpose == .eventProposal {
            guard var event = options.newEvent, isValidEvent(event) else {
                errorMessage = "Add an event title and valid dates before publishing."
                return false
            }
            event.hostID = me.id; event.audience = options.audience
            event.goingIDs.insert(me.id)
            eventID = event.id
            candidate.tribe.events.removeAll { $0.id == event.id }
            candidate.tribe.events.append(event)
        } else if let eventID, !visibleEvents.contains(where: { $0.id == eventID }) {
            errorMessage = "This event is no longer available. Choose another event."
            return false
        }
        for (index, media) in draft.items.enumerated() {
            let id = ids[index]
            guard !candidate.seed.photos.contains(where: { $0.id == id }) else { continue }
            candidate.seed.photos.append(JournalPhoto(id: id, ownerID: me.id, filename: media.filename,
                date: media.date, location: "", kind: media.kind, isReflection: options.purpose == .dailyReflection))
            candidate.tribe.posts[id] = PostContext(purpose: options.purpose, audience: options.audience,
                eventID: eventID, questionID: draft.questionID, questionText: draft.questionText,
                includeInBook: options.includeInBook,
                bookRecipientIDs: options.bookRecipientIDs.intersection(options.audience.recipientIDs),
                discoveryEligible: options.discoveryEligible)
        }
        candidate.tribe.drafts.removeAll { $0.id == draft.id }
        return commitState(candidate)
    }

    var visibleEvents: [TribeEvent] {
        state.tribe.events.filter { $0.audience.permits(ownerID: $0.hostID, viewerID: me.id) }
            .sorted { $0.startDate < $1.startDate }
    }

    func event(_ id: String) -> TribeEvent? { visibleEvents.first { $0.id == id } }

    func isValidEvent(_ event: TribeEvent) -> Bool {
        !event.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && event.startDate.timeIntervalSince1970.isFinite
            && (event.endDate == nil || event.endDate! >= event.startDate)
    }

    @discardableResult
    func saveEvent(_ event: TribeEvent) -> Bool {
        guard isValidEvent(event), event.hostID == me.id else {
            errorMessage = "An event needs a title and valid dates."
            return false
        }
        var candidate = state
        candidate.tribe.events.removeAll { $0.id == event.id }
        candidate.tribe.events.append(event)
        return commitState(candidate)
    }

    @discardableResult
    func setAttendance(eventID: String, going: Bool?) -> Bool {
        guard let event = event(eventID), let index = state.tribe.events.firstIndex(where: { $0.id == event.id }) else { return false }
        var candidate = state
        candidate.tribe.events[index].goingIDs.remove(me.id)
        candidate.tribe.events[index].notGoingIDs.remove(me.id)
        if going == true { candidate.tribe.events[index].goingIDs.insert(me.id) }
        if going == false { candidate.tribe.events[index].notGoingIDs.insert(me.id) }
        return commitState(candidate)
    }

    func eventPosts(_ eventID: String) -> [JournalPhoto] {
        guard event(eventID) != nil else { return [] }
        return state.seed.photos.filter { postContext(for: $0.id)?.eventID == eventID && canView($0) }
            .sorted { $0.date < $1.date }
    }
}
