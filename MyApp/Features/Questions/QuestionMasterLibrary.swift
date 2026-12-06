import Foundation

enum QuestionCategory: String, CaseIterable, Identifiable {
    case everyday = "Everyday"
    case people = "People"
    case roots = "Roots"
    case becoming = "Becoming"
    case curiosity = "Curiosity"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .everyday: "sun.max"
        case .people: "person.2"
        case .roots: "tree"
        case .becoming: "leaf"
        case .curiosity: "sparkles"
        }
    }
}

struct ReflectionQuestion: Identifiable, Hashable {
    let id: String
    let text: String
    let category: QuestionCategory
    var followsQuestionID: String? = nil
    var invitation: String
}

/// A small authored library for the demo. IDs remain stable when copy changes,
/// so saved answers and drafts always retain their original question context.
enum QuestionMasterLibrary {
    static let questions: [ReflectionQuestion] = [
        ReflectionQuestion(id: "small-moment", text: "What small moment from today would you like to remember?", category: .everyday,
                           invitation: "A whole day can fit inside one small detail."),
        ReflectionQuestion(id: "feel-yourself", text: "When did you feel most like yourself this week?", category: .everyday,
                           invitation: "There isn't a right answer. Start with whatever comes to mind."),
        ReflectionQuestion(id: "quiet-gratitude", text: "What are you quietly grateful for right now?", category: .everyday,
                           invitation: "It can be something ordinary."),
        ReflectionQuestion(id: "learned-from-someone", text: "Who taught you something you still carry with you?", category: .people,
                           invitation: "Tell the story of the person, not just the lesson."),
        ReflectionQuestion(id: "feel-understood", text: "What helps you feel understood by a friend?", category: .people,
                           invitation: "Think of a time someone really got you."),
        ReflectionQuestion(id: "showing-up", text: "How would you like to show up for your people this month?", category: .people,
                           invitation: "A little intention can become a plan."),
        ReflectionQuestion(id: "home-feeling", text: "What place, person or ritual feels like home to you?", category: .roots,
                           invitation: "You can begin anywhere in your story."),
        ReflectionQuestion(id: "younger-self", text: "What would your younger self be surprised to learn about your life now?", category: .roots,
                           invitation: "Let the distance between then and now be part of the answer."),
        ReflectionQuestion(id: "family-tradition", text: "What tradition would you like to carry forward, or make your own?", category: .roots,
                           invitation: "It might be something you inherited, or something new."),
        ReflectionQuestion(id: "changing-mind", text: "What have you changed your mind about recently?", category: .becoming,
                           invitation: "You don't have to have it all figured out."),
        ReflectionQuestion(id: "future-ordinary-day", text: "What would a good, ordinary day look like a year from now?", category: .becoming,
                           invitation: "Picture the small things as well as the big ones."),
        ReflectionQuestion(id: "proud-effort", text: "What effort are you proud of, even if nobody noticed?", category: .becoming,
                           invitation: "Give yourself a moment to notice it."),
        ReflectionQuestion(id: "wish-more-people", text: "What's something you wish more people were into?", category: .curiosity,
                           invitation: "Your enthusiasm is a good place to start."),
        ReflectionQuestion(id: "try-together", text: "What would you love to try with a friend?", category: .curiosity,
                           invitation: "Maybe this becomes your next little adventure."),
        ReflectionQuestion(id: "unexpected-joy", text: "What has surprised you by becoming a source of joy?", category: .curiosity,
                           invitation: "Sometimes the best parts of life sneak up on us."),
        ReflectionQuestion(id: "small-moment-meaning", text: "What did that moment help you notice about what matters to you?", category: .everyday,
                           followsQuestionID: "small-moment", invitation: "A follow-up to the moment you chose to keep."),
        ReflectionQuestion(id: "pass-on-lesson", text: "How has that person's lesson changed the way you treat others?", category: .people,
                           followsQuestionID: "learned-from-someone", invitation: "A follow-up to someone who shaped your story."),
        ReflectionQuestion(id: "home-share", text: "What part of that feeling of home would you like to share with someone?", category: .roots,
                           followsQuestionID: "home-feeling", invitation: "A follow-up to the place or ritual you described."),
        ReflectionQuestion(id: "future-first-step", text: "What's one small step you could take toward that day this week?", category: .becoming,
                           followsQuestionID: "future-ordinary-day", invitation: "A follow-up to the ordinary day you imagined."),
        ReflectionQuestion(id: "invite-enthusiasm", text: "How would you introduce a friend to that interest?", category: .curiosity,
                           followsQuestionID: "wish-more-people", invitation: "A follow-up to something you love.")
    ]

    static func question(_ id: String) -> ReflectionQuestion? { questions.first { $0.id == id } }

    static func available(answeredIDs: Set<String>, category: QuestionCategory? = nil) -> [ReflectionQuestion] {
        questions.filter { question in
            !answeredIDs.contains(question.id)
                && (category == nil || question.category == category)
                && (question.followsQuestionID.map { answeredIDs.contains($0) } ?? true)
        }
    }

    /// Only durable source posts belonging to this owner count as answers.
    /// Metadata left behind by a deleted source and other people's answers do not.
    static func answerPhotos(ownerID: String, photos: [JournalPhoto], contexts: [String: PostContext], questionID: String? = nil) -> [JournalPhoto] {
        photos.filter { photo in
            guard photo.ownerID == ownerID, let id = contexts[photo.id]?.questionID, !id.isEmpty else { return false }
            return questionID == nil || questionID == id
        }.sorted { left, right in
            left.date == right.date ? left.id < right.id : left.date < right.date
        }
    }

    static func answeredIDs(ownerID: String, photos: [JournalPhoto], contexts: [String: PostContext]) -> Set<String> {
        Set(answerPhotos(ownerID: ownerID, photos: photos, contexts: contexts).compactMap { contexts[$0.id]?.questionID })
    }

    static func draftQuestions(_ drafts: [PublicationDraft]) -> [PublicationDraft] {
        drafts.filter { draft in
            guard let id = draft.questionID else { return false }
            return !id.isEmpty && !draft.items.isEmpty
        }.sorted {
            let first = $0.items.first?.date ?? .distantPast, second = $1.items.first?.date ?? .distantPast
            return first == second ? $0.id < $1.id : first > second
        }
    }
}
