import SwiftUI

struct SharedActivitiesSection: View {
    let personID: String
    var onMessage: () -> Void = {}
    @Environment(AppStore.self) private var store
    @State private var expanded = false
    @State private var selected: TorontoAdventure?
    @State private var messageAfterClosing = false
    private var past: [SharedActivityJournal.Visit] { store.sharedActivities.past(owner: store.me.id, person: personID) }
    private var next: [TorontoAdventure] { store.sharedActivities.next(owner: store.me.id, person: personID) }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Together").font(JournalStyle.heading(26)).tracking(-0.5)
                Spacer()
                Button { withAnimation(.smooth(duration: 0.25)) { expanded.toggle() } } label: {
                    Image(systemName: "ellipsis").font(.system(size: 21)).frame(width: 44, height: 38)
                }.buttonStyle(.plain).accessibilityLabel("All shared activities").accessibilityIdentifier("profile.activities.more")
            }
            Text("Next").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            ForEach(Array(next.prefix(expanded ? next.count : 2))) { plan in
                HStack(spacing: 12) {
                    planButton(plan)
                    Button {
                        if store.sharedActivities.markDone(plan, owner: store.me.id, person: personID) {
                            OracleFeedback.play(.tap, haptics: store.state.hapticsEnabled)
                        }
                    } label: { Image(systemName: "checkmark.circle").font(.system(size: 21)).frame(width: 38, height: 42) }
                        .buttonStyle(.plain).accessibilityLabel("Mark \(plan.title) done").accessibilityIdentifier("activity.done.\(plan.id)")
                    Button { message(plan) } label: { Image(systemName: "bubble.left").font(.system(size: 18)).frame(width: 36, height: 42) }
                        .buttonStyle(.plain).accessibilityLabel("Plan \(plan.title) in chat").accessibilityIdentifier("discovery.activity.chat.\(plan.id)")
                }
            }
            Text("Past").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).padding(.top, 8)
            ForEach(Array(past.prefix(expanded ? past.count : 1))) { visit in
                if let plan = TorontoAdventure.all.first(where: { $0.id == visit.planID }) {
                    HStack(spacing: 12) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(DiscoveryStyle.forest)
                        planButton(plan, date: visit.date)
                    }.accessibilityIdentifier("activity.completed.\(plan.id)")
                }
            }
            if let error = store.sharedActivities.errorMessage { Text(error).font(.footnote).foregroundStyle(.red) }
        }.accessibilityElement(children: .contain).accessibilityIdentifier("profile.activities")
            .sheet(item: $selected, onDismiss: { if messageAfterClosing { messageAfterClosing = false; onMessage() } }) { plan in
                NavigationStack {
                    ScrollView {
                        TorontoAdventureView(adventure: plan) {
                            store.activityDrafts["\(store.me.id)|\(personID)"] = plan
                            messageAfterClosing = true; selected = nil
                        }.padding(20)
                    }.background(JournalStyle.background)
                        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { selected = nil } } }
                }.journalSheet()
            }
    }
    private func planButton(_ plan: TorontoAdventure, date: Date? = nil) -> some View {
        Button { selected = plan } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(plan.title).font(.system(size: 15, weight: .medium)).multilineTextAlignment(.leading)
                Text(date.map { $0.formatted(.dateTime.month(.abbreviated).day()) } ?? plan.venue)
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.buttonStyle(.plain)
    }
    private func message(_ plan: TorontoAdventure) {
        store.activityDrafts["\(store.me.id)|\(personID)"] = plan
        onMessage()
    }
}
