import SwiftUI
import UIKit

enum AppTab: String, CaseIterable {
    case home = "Home", friends = "Discover", capture = "Record", messages = "Messages", profile = "Profile"
    var symbol: String {
        switch self {
        case .home: "house"
        case .friends: "person.2"
        case .capture: "record.circle"
        case .messages: "bubble.left"
        case .profile: "person.crop.circle"
        }
    }
}

struct RootView: View {
    @Environment(AppStore.self) private var store
    @State private var selected: AppTab = .home

    var body: some View {
        AccountRootView(accountID: store.me.id, selected: $selected).id(store.me.id)
            .onChange(of: store.me.id) { _, _ in selected = .profile }
    }
}

private struct AccountRootView: View {
    let accountID: String
    @Binding var selected: AppTab
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var discovery: DiscoveryModel
    @State private var linkedPerson: Person?
    @State private var addingMedia = false
    @State private var conversationPerson: Person?
    @State private var keyboardVisible = false

    init(accountID: String, selected: Binding<AppTab>) {
        self.accountID = accountID
        _selected = selected
        _discovery = State(initialValue: DiscoveryModel(persistenceURL: DiscoveryModel.persistenceURL(for: accountID),
                                                       resetsWithDemo: true, demoMode: true))
    }

    var body: some View {
        @Bindable var store = store
        VStack(spacing: 0) {
            TabView(selection: $selected) {
                // Hide the system bar from each tab so switching tabs cannot reveal it above AppTabBar.
                Tab("Home", systemImage: "house", value: AppTab.home) {
                    NavigationStack {
                        HomeView(model: discovery, onMessage: openConversation, onSaved: { selected = .profile })
                            .toolbar(.hidden, for: .navigationBar)
                    }.toolbarVisibility(.hidden, for: .tabBar)
                }
                Tab("Discover", systemImage: "person.2", value: AppTab.friends) {
                    FriendsDiscoveryView(model: discovery, onMessage: openConversation).toolbarVisibility(.hidden, for: .tabBar)
                }
                Tab("Messages", systemImage: "bubble.left", value: AppTab.messages) {
                    NavigationStack {
                        MessagesView(selectedPerson: $conversationPerson).toolbar(.hidden, for: .navigationBar)
                    }.toolbarVisibility(.hidden, for: .tabBar)
                }
                Tab("Profile", systemImage: "person.crop.circle", value: AppTab.profile) {
                    NavigationStack {
                        ProfileView(personID: store.me.id)
                            .toolbar(.hidden, for: .navigationBar)
                            .navigationDestination(item: $linkedPerson) { person in
                                PersonDetailView(personID: person.id)
                            }
                    }.toolbarVisibility(.hidden, for: .tabBar)
                }
            }
            // Give every navigation stack real layout space above the persistent toolbar.
            if !keyboardVisible {
                AppTabBar(selection: $selected) { addingMedia = true }
            }
        }
        .background(JournalStyle.background)
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                store.refreshDisplayDate()
                let now = Date()
                let midnight = JournalCalendar.calendar.date(byAdding: .day, value: 1,
                    to: JournalCalendar.calendar.startOfDay(for: now)) ?? now.addingTimeInterval(60)
                do { try await Task.sleep(for: .seconds(min(60, max(0.2, midnight.timeIntervalSinceNow + 0.1)))) }
                catch { return }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            store.refreshDisplayDate()
        }
        // Keep the navigation controls below the keyboard; each text composer
        // continues to follow SwiftUI's native keyboard safe area.
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardVisible = false
        }
        .onOpenURL { url in
            guard url.scheme == "journal", url.host == "profile",
                  let id = url.pathComponents.last, let person = store.person(id) else { return }
            selected = .profile
            linkedPerson = person
        }
        .sensoryFeedback(.selection, trigger: selected) { _, _ in store.state.hapticsEnabled }
        .sheet(isPresented: $addingMedia) {
            AddMediaSheet(date: store.displayDate, onSaved: { selected = .profile }).journalSheet()
        }
        .alert("Couldn't save changes", isPresented: Binding(
            get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } }
        )) { Button("OK") { store.errorMessage = nil } } message: {
            Text(store.errorMessage ?? "")
        }
    }

    private func openConversation(_ person: Person) {
        conversationPerson = person
        selected = .messages
    }
}

private struct AppTabBar: View {
    @Environment(AppStore.self) private var store
    @Binding var selection: AppTab
    var addMedia: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bounceCounts: [AppTab: Int] = [:]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                Button {
                    if tab == .capture {
                        bounceCounts[tab, default: 0] += 1
                        addMedia()
                    } else if selection != tab {
                        bounceCounts[tab, default: 0] += 1
                        selection = tab
                    }
                } label: {
                    tabIcon(tab).font(.system(size: 25, weight: .regular))
                        .foregroundStyle(selection == tab ? Color.primary : Color.secondary)
                        .frame(maxWidth: .infinity).frame(height: 49)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(tab.rawValue)
                    .disabled(tab == .capture && store.isCapturingMedia)
                    .accessibilityIdentifier(tab == .capture ? "tab.capture" : tab == .friends ? "tab.friends" : "tab.\(tab.rawValue.lowercased())")
                    .accessibilityAddTraits(selection == tab ? .isSelected : [])
            }
        }
            .background(JournalStyle.background.ignoresSafeArea(edges: .bottom))
    }

    @ViewBuilder private func tabIcon(_ tab: AppTab) -> some View {
        let symbol = tab == .profile && selection == .profile ? "person.crop.circle.fill" : tab.symbol
        if reduceMotion { Image(systemName: symbol) }
        else { Image(systemName: symbol).symbolEffect(.bounce, value: bounceCounts[tab, default: 0]) }
    }
}
