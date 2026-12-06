import SwiftUI

struct TribeMembershipSheet: View {
    let personID: String
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var feedback = 0

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("\(store.person(personID)?.name ?? "Your friend") belongs to one main level and can join any number of groups.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Section("Main tribe") {
                    ForEach(store.tribes.mainTribes) { tribe in
                        Button {
                            if store.tribes.move(personID, to: tribe.id) { feedback += 1 }
                        } label: {
                            HStack {
                                Text(tribe.name).foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: store.tribes.mainTier(for: personID)?.id == tribe.id ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(.secondary)
                            }
                        }.accessibilityIdentifier("tribes.membership.main.\(tribe.id)")
                    }
                }
                Section("Independent groups") {
                    if store.tribes.groups.isEmpty { Text("Create a group from the bottom of Tribes.").foregroundStyle(.secondary) }
                    ForEach(store.tribes.groups) { tribe in
                        Toggle(tribe.name, isOn: Binding(
                            get: { store.tribes.groups.first(where: { $0.id == tribe.id })?.memberIDs.contains(personID) == true },
                            set: { if store.tribes.setGroupMembership(personID, groupID: tribe.id, included: $0) { feedback += 1 } }
                        )).accessibilityIdentifier("tribes.membership.group.\(tribe.id)")
                    }
                }
                if let error = store.tribes.persistenceError { Text(error).foregroundStyle(.red) }
            }.navigationTitle("Their tribes").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }.onAppear { store.tribes.reconcile(friendIDs: store.friends.map(\.id)) }
            .sensoryFeedback(.selection, trigger: feedback) { _, _ in store.state.hapticsEnabled }
    }
}
