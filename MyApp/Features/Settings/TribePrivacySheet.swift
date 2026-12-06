import SwiftUI

struct TribePrivacySheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("Your story stays yours.").font(JournalStyle.heading(34))
                    section("On this device", "Oracle saves your recordings, call audio, transcripts and messages on this iPhone. Discovery results and other people's activity are sample content. This demo does not synchronize separate phones.")
                    section("Your recordings", "New video, audio and Oracle call recordings are private. Your profile keeps their original audio and dates.")
                    section("Camera, microphone and voice", "New recordings use OpenAI for transcription and journal summaries through your Mac. If you connect OpenRouter, its providers handle transcription. Live Oracle calls stream audio to OpenAI. Your original recordings, transcripts and summaries save on this iPhone. Contacts and messages are not sent. The Mac relay does not store audio or transcripts.")
                    section("Maps and calendars", "Apple provides map services. You can choose a manual location instead of sharing device location. Adding an event to Calendar opens Apple's editor, where you choose whether and where to save it.")
                    section("Sharing and keeping a copy", "Share actions use the iPhone's share sheet. Your call recordings and transcripts stay in your local profile. Export anything you want to keep before removing the app; removing it can remove its local data.")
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
