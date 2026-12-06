import SwiftUI

struct QuestionMasterDrawer: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var presentation: QuestionPresentation?
    @State private var showsAnswers = false
    @State private var selectionTick = 0

    private var answers: [JournalPhoto] {
        QuestionMasterLibrary.answerPhotos(ownerID: store.me.id, photos: store.state.seed.photos, contexts: store.state.tribe.posts)
    }
    private var answeredIDs: Set<String> {
        QuestionMasterLibrary.answeredIDs(ownerID: store.me.id, photos: store.state.seed.photos, contexts: store.state.tribe.posts)
    }
    private var questions: [ReflectionQuestion] { Array(QuestionMasterLibrary.available(answeredIDs: answeredIDs).prefix(3)) }
    private var drafts: [PublicationDraft] { QuestionMasterLibrary.draftQuestions(store.state.tribe.drafts) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    introduction
                    if !drafts.isEmpty { inProgress }
                    availableQuestions
                    if !answers.isEmpty { savedAnswers }
                }.padding(.horizontal, 22).padding(.top, 14).padding(.bottom, 28)
            }
            .scrollIndicators(.hidden).background(JournalStyle.background)
            .navigationTitle("").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close Question Master").accessibilityIdentifier("questions.close")
                }
            }
        }
        .presentationDetents([.large]).presentationDragIndicator(.visible).presentationCornerRadius(38)
        .accessibilityElement(children: .contain).accessibilityIdentifier("questions.drawer")
        .sheet(item: $presentation) { destination in
            switch destination {
            case .record(let question): QuestionCaptureSheet(question: question).journalSheet()
            case .resume(let draft): PostComposerSheet(draft: draft) { presentation = nil }.journalSheet()
            case .source(let reference): SourceRecordingView(reference: reference).journalSheet()
            }
        }
        .sensoryFeedback(.selection, trigger: selectionTick) { _, _ in store.state.hapticsEnabled }
    }

    private var introduction: some View {
        Text("A little room\nfor your story.").font(JournalStyle.heading(38)).tracking(-1)
            .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    }

    private var inProgress: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Waiting for you").font(.headline).accessibilityAddTraits(.isHeader)
            ForEach(drafts) { draft in
                Button { presentation = .resume(draft) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "tray").font(.system(size: 19)).frame(width: 30)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(draft.questionText ?? QuestionMasterLibrary.question(draft.questionID ?? "")?.text ?? "Your answer")
                                .font(.subheadline.weight(.medium)).multilineTextAlignment(.leading)
                            Text("Continue your saved draft").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }.padding(16).background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 20))
                }.buttonStyle(.plain).accessibilityIdentifier("questions.draft.\(draft.id)")
            }
        }
    }

    private var availableQuestions: some View {
        VStack(alignment: .leading, spacing: 14) {
            if questions.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("A good place to pause.").font(JournalStyle.heading(26))
                }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
                    .background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 24))
                    .accessibilityIdentifier("questions.empty")
            } else {
                ForEach(questions) { question in questionCard(question) }
            }
        }
    }

    private func questionCard(_ question: ReflectionQuestion) -> some View {
        Button {
            selectionTick += 1
            presentation = .record(question)
        } label: {
            VStack(alignment: .leading, spacing: 18) {
                Text(question.text).font(JournalStyle.heading(27)).tracking(-0.5)
                    .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                HStack {
                    Text("Answer with a video").font(.subheadline.weight(.semibold))
                    Spacer()
                    Image(systemName: "video").font(.system(size: 19))
                }.padding(.top, 2)
            }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
                .background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 25))
                .overlay(RoundedRectangle(cornerRadius: 25).stroke(JournalStyle.line, lineWidth: 0.7))
                .contentShape(RoundedRectangle(cornerRadius: 25))
        }.buttonStyle(.plain).accessibilityIdentifier("questions.card.\(question.id)")
            .accessibilityHint("Opens the camera. Recording starts only when you choose.")
    }

    private var savedAnswers: some View {
        DisclosureGroup(isExpanded: $showsAnswers) {
            VStack(spacing: 12) {
                ForEach(answers.reversed()) { answer in
                    answerRow(answer)
                }
            }.padding(.top, 14)
        } label: {
            Label("Your saved answers", systemImage: "books.vertical")
                .font(.headline).foregroundStyle(.primary)
        }.tint(.primary)
    }

    private func answerRow(_ answer: JournalPhoto) -> some View {
        let context = store.postContext(for: answer.id)
        let title = context?.questionText ?? QuestionMasterLibrary.question(context?.questionID ?? "")?.text ?? "Your answer"
        return Button { presentation = .source(SourceReference(postID: answer.id)) } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: answer.kind == .video ? "play.circle" : "doc.text").font(.system(size: 24)).padding(.top, 3)
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                    Text(answer.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        Label(context?.audience.isPrivate == false ? "Shared" : "Only you", systemImage: context?.audience.isPrivate == false ? "person.2" : "lock")
                        if context?.includeInBook == true { Image(systemName: "book.closed").accessibilityLabel("Included in your book") }
                        if context?.discoveryEligible == true { Image(systemName: "sparkles").accessibilityLabel("Discovery use allowed") }
                    }.font(.caption2).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(.plain).accessibilityIdentifier("questions.answer.\(answer.id)")
    }
}

private enum QuestionPresentation: Identifiable {
    case record(ReflectionQuestion)
    case resume(PublicationDraft)
    case source(SourceReference)
    var id: String {
        switch self {
        case .record(let question): "record-\(question.id)"
        case .resume(let draft): "draft-\(draft.id)"
        case .source(let reference): "source-\(reference.id)"
        }
    }
}

private struct QuestionCaptureSheet: View {
    let question: ReflectionQuestion
    @State private var captureDate = Date()
    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                Text("YOUR QUESTION").font(.caption2.weight(.semibold)).tracking(1.5).foregroundStyle(.secondary)
                Text(question.text).font(.subheadline.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).padding(.top, 16).padding(.bottom, 6)
                .accessibilityElement(children: .combine).accessibilityIdentifier("questions.capture.prompt")
            AddMediaSheet(date: captureDate, initialPurpose: .note, questionID: question.id, questionText: question.text)
        }.background(JournalStyle.background)
    }
}
