import SwiftUI

struct OracleTranscriptView: View {
    let fragments: [OracleTranscriptFragment]
    var body: some View {
        LazyVStack(spacing: 10) {
            ForEach(OracleTranscriptBubble.groups(fragments)) { bubble in
                HStack {
                    if bubble.speaker == .user { Spacer(minLength: 36) }
                    Text(bubble.text).font(.system(size: 15)).textSelection(.enabled)
                        .padding(.horizontal, 15).padding(.vertical, 11)
                        .background(bubble.speaker == .user ? JournalStyle.field : JournalStyle.surface,
                                    in: RoundedRectangle(cornerRadius: 20))
                        .frame(maxWidth: .infinity, alignment: bubble.speaker == .user ? .trailing : .leading)
                    if bubble.speaker == .assistant { Spacer(minLength: 36) }
                }.id(bubble.id).accessibilityIdentifier("oracle.transcript.\(bubble.speaker.rawValue)")
            }
        }.padding(.horizontal, 20).padding(.vertical, 10)
    }
}

struct OracleVoicePreferencesView: View {
    let personID: String
    @Environment(AppStore.self) private var store
    @State private var preferences: OracleVoicePreferences
    init(personID: String) {
        self.personID = personID
        _preferences = State(initialValue: .load(for: personID))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Oracle voice").font(.headline)
            Picker("Voice", selection: $preferences.voice) {
                ForEach(OracleVoicePreferences.voices, id: \.self) { voice in Text(voice.capitalized).tag(voice) }
            }.accessibilityIdentifier("oracle.settings.voice")
            Picker("Accent", selection: $preferences.accent) {
                ForEach(OracleVoicePreferences.accents, id: \.self) { accent in Text(accent).tag(accent) }
            }.accessibilityIdentifier("oracle.settings.accent")
            Picker("Speaking style", selection: $preferences.speakingStyle) {
                ForEach(OracleVoicePreferences.styles, id: \.self) { style in Text(style).tag(style) }
            }.accessibilityIdentifier("oracle.settings.style")
        }.pickerStyle(.menu).disabled(store.isCapturingMedia)
            .padding(20).background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 22))
            .onChange(of: preferences) { _, value in value.save(for: personID) }
    }
}

struct OracleCallDetailView: View {
    let recording: JournalPhoto
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    InlineJournalMedia(photo: recording).frame(height: 250)
                    if let metadata = recording.oracleCall { OracleTranscriptView(fragments: metadata.transcript) }
                }
            }.navigationTitle("Oracle").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
                .background(JournalStyle.background)
        }.journalSheet()
    }
}
