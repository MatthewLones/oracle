import SwiftUI

struct TribePrivacySheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("Your story stays yours.").font(JournalStyle.heading(34))
                    section("On this device", "This is a local Tribe demo. Your recordings, drafts, messages, tribes and events are saved on this iPhone. Other people's activity and locations are sample content. This demo doesn't connect separate phones or publish to a Tribe server.")
                    section("Choose who a story is for", "You choose a main tribe and optional groups when saving a post. Private saves stay out of shared feeds. Book use and Discovery use have separate controls. These audience choices demonstrate the intended experience on this device.")
                    section("Camera, microphone and voice", "Camera and microphone access are used only for the recording actions you choose. Oracle uses on-device speech recognition when supported; otherwise you can type. Demo summaries are prepared from the supplied sample recordings; new recordings may not have a summary yet.")
                    section("Maps and calendars", "Apple provides map services. You can choose a manual location instead of sharing device location. Adding an event to Calendar opens Apple's editor, where you choose whether and where to save it.")
                    section("Sharing and keeping a copy", "Nothing is sent to another app until you use a share or calendar action. Your original recordings are retained. Export anything you want to keep before removing the app; removing it can remove its local data.")
                    section("Use Tribe thoughtfully", "Use recordings you have permission to share. Respect other people's privacy and do not use the demo for harassment or abusive content. A connected public service and its support and policy details will be introduced separately.")
                }.padding(24)
            }.navigationTitle("Privacy").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
    }
    private func section(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 8) { Text(title).font(.headline); Text(body).font(.body).foregroundStyle(.secondary) }
    }
}
