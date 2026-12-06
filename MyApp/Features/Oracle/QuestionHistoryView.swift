import SwiftUI

struct QuestionHistoryView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    private var questions: [ReflectionQuestion] {
        let progress = store.reflections.snapshot(for: store.me.id)
        let recorded = QuestionMasterLibrary.answeredIDs(ownerID: store.me.id, photos: store.state.seed.photos, contexts: store.state.tribe.posts)
        let known = progress.offeredIDs.union(progress.rejectedIDs).union(progress.answeredIDs).union(recorded)
        return QuestionMasterLibrary.questions.filter { known.contains($0.id) }
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(questions) { question in
                        NavigationLink { QuestionAnswerHistory(question: question) } label: {
                            HStack(spacing: 16) {
                                Text(question.text).font(JournalStyle.heading(24)).tracking(-0.4).multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.system(size: 12))
                            }.padding(20).background(JournalStyle.field, in: RoundedRectangle(cornerRadius: 22))
                        }.buttonStyle(.plain).accessibilityIdentifier("history.question.\(question.id)")
                    }
                    if questions.isEmpty { Text("Your questions will stay here.").font(.system(size: 15)).foregroundStyle(.secondary).padding(.top, 35) }
                }.padding(22)
            }.scrollIndicators(.hidden).background(JournalStyle.background)
                .navigationTitle("Your questions").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close question history") } }
        }.accessibilityIdentifier("profile.question-history")
    }
}

private struct QuestionAnswerHistory: View {
    let question: ReflectionQuestion
    @Environment(AppStore.self) private var store
    @State private var source: SourceReference?
    private var texts: [ReflectionTextAnswer] {
        store.reflections.snapshot(for: store.me.id).textAnswers.filter { $0.questionID == question.id }
    }
    private var recordings: [JournalPhoto] {
        QuestionMasterLibrary.answerPhotos(ownerID: store.me.id, photos: store.state.seed.photos, contexts: store.state.tribe.posts, questionID: question.id)
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text(question.text).font(JournalStyle.heading(30)).tracking(-0.5)
                ForEach(texts) { answer in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(answer.date.formatted(.dateTime.month().day().year())).font(.system(size: 12)).foregroundStyle(.secondary)
                        Text(answer.text).font(.system(size: 17)).lineSpacing(5)
                    }.padding(20).frame(maxWidth: .infinity, alignment: .leading).background(JournalStyle.field, in: RoundedRectangle(cornerRadius: 22))
                }
                ForEach(recordings) { recording in
                    Button { source = SourceReference(postID: recording.id, seconds: 0) } label: {
                        HStack(spacing: 14) {
                            Image(systemName: recording.kind == .video ? "video" : recording.oracleCall == nil ? "waveform" : "phone")
                            Text(recording.date.formatted(.dateTime.month().day().hour().minute())).font(.system(size: 15))
                            Spacer(); Image(systemName: "play.fill").font(.system(size: 12))
                        }.padding(20).background(JournalStyle.field, in: RoundedRectangle(cornerRadius: 22))
                    }.buttonStyle(.plain).accessibilityIdentifier("history.answer.\(recording.id)")
                }
                if texts.isEmpty && recordings.isEmpty { Text("Not answered yet").font(.system(size: 15)).foregroundStyle(.secondary) }
            }.padding(24)
        }.background(JournalStyle.background).navigationBarTitleDisplayMode(.inline)
            .sheet(item: $source) { SourceRecordingView(reference: $0).journalSheet() }
    }
}
