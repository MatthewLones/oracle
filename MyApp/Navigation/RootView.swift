import SwiftUI
import UIKit

enum AppTab: String, CaseIterable {
    case home = "Oracle", friends = "Discover", messages = "Messages", profile = "Profile"
    var symbol: String {
        switch self {
        case .home: "waveform.circle"
        case .friends: "person.2"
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
    @State private var conversationPerson: Person?
    @State private var keyboardVisible = false
    @State private var saveCelebration: RecordingSaveEvent?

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
                Tab("Oracle", systemImage: "waveform.circle", value: AppTab.home) {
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
                AppTabBar(selection: $selected, discoveries: discovery.unreadDiscoveryCount)
            }
        }
        .background(JournalStyle.background)
        .overlayPreferenceValue(RecordingSaveAnchors.self) { anchors in
            GeometryReader { geometry in
                if let event = saveCelebration {
                    let start = anchors[.orb].map { geometry[$0] }
                    let end = anchors[.profile].map { geometry[$0] }
                    RecordingSavedCelebration(event: event,
                        origin: CGPoint(x: start?.midX ?? geometry.size.width / 2, y: start?.midY ?? geometry.size.height * 0.42),
                        destination: CGPoint(x: end?.midX ?? geometry.size.width * 0.875, y: end?.midY ?? geometry.size.height - 28)) {
                            if saveCelebration?.id == event.id { saveCelebration = nil }
                        }.id(event.id)
                }
            }.allowsHitTesting(false)
        }
        .onChange(of: store.recordingSaveEvent?.id) { _, _ in saveCelebration = store.recordingSaveEvent }
        .task(id: store.me.id) {
            store.seedMoreDemoMessages()
            await store.journal.processPending(store: store)
        }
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
    var discoveries = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bounceCounts: [AppTab: Int] = [:]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                Button {
                    if selection != tab {
                        OracleFeedback.play(.tap, haptics: store.state.hapticsEnabled)
                        bounceCounts[tab, default: 0] += 1
                        selection = tab
                    }
                } label: {
                    tabIcon(tab).font(.system(size: 25, weight: .regular))
                        .foregroundStyle(selection == tab ? Color.primary : Color.secondary)
                        .frame(maxWidth: .infinity).frame(height: 49)
                        .overlay(alignment: .top) {
                            if tab == .friends && discoveries > 0 {
                                Text(String(discoveries)).font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                                    .padding(.horizontal, 4).frame(minWidth: 15, minHeight: 15)
                                    .background(DiscoveryStyle.forest, in: Capsule()).offset(x: 16, y: 2)
                            }
                        }
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(tab.rawValue)
                    .accessibilityIdentifier(tab == .home ? "tab.home" : tab == .friends ? "tab.friends" : "tab.\(tab.rawValue.lowercased())")
                    .accessibilityAddTraits(selection == tab ? .isSelected : [])
                    .anchorPreference(key: RecordingSaveAnchors.self, value: .bounds) { tab == .profile ? [.profile: $0] : [:] }
            }
        }
            .background(JournalStyle.background.ignoresSafeArea(edges: .bottom))
            .overlay { Color.black.opacity(store.oracleFocused ? 0.7 : 0).ignoresSafeArea(edges: .bottom).allowsHitTesting(false) }
            .animation(.easeInOut(duration: 0.32), value: store.oracleFocused)
    }

    @ViewBuilder private func tabIcon(_ tab: AppTab) -> some View {
        let symbol = tab == .profile && selection == .profile ? "person.crop.circle.fill" : tab.symbol
        if reduceMotion { Image(systemName: symbol) }
        else { Image(systemName: symbol).symbolEffect(.bounce, value: bounceCounts[tab, default: 0]) }
    }
}
