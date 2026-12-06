import SwiftUI

@main
struct JournalApp: App {
    @State private var store = AppStore()
    @AppStorage("appearance") private var appearance = Appearance.system.rawValue

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .preferredColorScheme(Appearance(rawValue: appearance)?.colorScheme)
                .tint(.primary)
                .onAppear {
                    store.applyLaunchArguments()
                    _ = store.seedDemoEventsIfNeeded()
                }
        }
    }
}

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

