import SwiftUI

struct OracleRoundButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 60
    var selected = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * 0.36, weight: .regular))
                .foregroundStyle(selected ? Color.white : Color.primary)
                .frame(width: size, height: size)
                .background(selected ? Color(red: 0.2, green: 0.36, blue: 0.28) : JournalStyle.background, in: Circle())
                .overlay(Circle().stroke(JournalStyle.line, lineWidth: 0.6))
                .shadow(color: .black.opacity(0.08), radius: 9, x: 0, y: 4)
                .contentShape(Circle())
        }.buttonStyle(.plain).accessibilityLabel(label)
    }
}

struct OracleQuestionList: View {
    var onSelect: (ReflectionQuestion) -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var category: QuestionCategory?
    private var answered: Set<String> {
        QuestionMasterLibrary.answeredIDs(ownerID: store.me.id, photos: store.state.seed.photos, contexts: store.state.tribe.posts)
            .union(store.reflections.snapshot(for: store.me.id).answeredIDs)
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    ScrollView(.horizontal) {
                        HStack(spacing: 9) {
                            filter("All", category: nil)
                            ForEach(QuestionCategory.allCases) { filter($0.rawValue, category: $0) }
                        }.padding(.horizontal, 20)
                    }.scrollIndicators(.hidden)
                    LazyVStack(spacing: 10) {
                        ForEach(QuestionMasterLibrary.available(answeredIDs: answered, category: category)) { question in
                            Button {
                                OracleFeedback.play(.tap, haptics: store.state.hapticsEnabled)
                                onSelect(question); dismiss()
                            } label: {
                                HStack(spacing: 15) {
                                    Image(systemName: question.category.symbol).font(.system(size: 21)).frame(width: 30)
                                        .foregroundStyle(DiscoveryStyle.forest)
                                    Text(question.text).font(JournalStyle.heading(24)).tracking(-0.4)
                                        .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                                    Image(systemName: "arrow.up.right").font(.system(size: 14)).foregroundStyle(.secondary)
                                }.padding(20).background(JournalStyle.surface.opacity(0.65), in: RoundedRectangle(cornerRadius: 24))
                            }.buttonStyle(.plain).accessibilityIdentifier("questions.card.\(question.id)")
                        }
                        if QuestionMasterLibrary.available(answeredIDs: answered, category: category).isEmpty {
                            Image(systemName: "checkmark.circle").font(.system(size: 36, weight: .light)).padding(30)
                        }
                    }.padding(.horizontal, 20)
                }.padding(.vertical, 15)
            }.navigationTitle("Questions").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() }.accessibilityIdentifier("questions.close") } }
                .background(JournalStyle.background)
        }.accessibilityIdentifier("questions.drawer")
    }
    private func filter(_ title: String, category value: QuestionCategory?) -> some View {
        Button { category = value } label: {
            Text(title).font(.system(size: 13, weight: .medium)).padding(.horizontal, 16).padding(.vertical, 10)
                .background(category == value ? Color.primary : JournalStyle.field, in: Capsule())
                .foregroundStyle(category == value ? JournalStyle.background : Color.primary)
        }.buttonStyle(.plain).accessibilityIdentifier("questions.category.\(title)")
    }
}

struct OracleTextAnswerSheet: View {
    let question: ReflectionQuestion
    var onSaved: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var identifier = UUID().uuidString
    @State private var error: String?
    @FocusState private var focused: Bool
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 22) {
                Text(question.text).font(JournalStyle.heading(30)).tracking(-0.5).padding(.horizontal, 5)
                TextEditor(text: $text).font(.system(size: 17)).lineSpacing(6).focused($focused)
                    .scrollContentBackground(.hidden).padding(12)
                    .background(JournalStyle.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 22))
                    .accessibilityIdentifier("reflection.text")
                if let error { Text(error).font(.footnote).foregroundStyle(.red) }
            }.padding(22).background(JournalStyle.background)
                .navigationTitle("").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            guard store.reflections.complete(ownerID: store.me.id, questionID: question.id, answerID: identifier, text: text) != nil else {
                                error = "Couldn't save your answer. Try again."; return
                            }
                            focused = false; onSaved(); dismiss()
                        }.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .accessibilityIdentifier("reflection.text.save")
                    }
                }
                .onAppear { focused = true }
        }.interactiveDismissDisabled(!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
}

struct ReflectionRewardSheet: View {
    let award: ReflectionAward
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress = 0.0
    @State private var arrived = false
    private var tier: ReflectionTier { .current(points: award.total) }
    var body: some View {
        VStack(spacing: 22) {
            Text("Congratulations").font(JournalStyle.heading(35)).tracking(-0.8)
            ZStack {
                Circle().stroke(JournalStyle.field, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                Circle().trim(from: 0, to: progress).stroke(DiscoveryStyle.forest, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 9) {
                    Image(systemName: tier.symbol).font(.system(size: 45, weight: .light))
                        .symbolEffect(.bounce, value: arrived)
                    Text(tier.name).font(JournalStyle.heading(26))
                }.foregroundStyle(DiscoveryStyle.forest)
            }.frame(width: 160, height: 160).scaleEffect(arrived || reduceMotion ? 1 : 0.9)
            HStack {
                tierLabel(tier)
                Spacer()
                Text("+\(award.points)").font(JournalStyle.heading(37)).contentTransition(.numericText())
                Spacer()
                tierLabel(tier.next)
            }.padding(.horizontal, 30)
            Text("Gaining levels").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
            Button("Done") { dismiss() }.buttonStyle(DiscoveryNeutralButton()).padding(.horizontal, 28)
        }.padding(.top, 28).padding(.bottom, 26).background(JournalStyle.background)
            .accessibilityElement(children: .contain).accessibilityIdentifier("reflection.reward")
            .task {
                progress = tier.progress(points: award.previousTotal)
                withAnimation(reduceMotion ? nil : .spring(duration: 0.9, bounce: 0.13).delay(0.15)) {
                    arrived = true; progress = tier.progress(points: award.total)
                }
                OracleFeedback.play(.success, haptics: store.state.hapticsEnabled)
            }
    }
    private func tierLabel(_ value: ReflectionTier) -> some View {
        VStack(spacing: 7) {
            Image(systemName: value.symbol).font(.system(size: 21, weight: .light))
            Text(value.name).font(.system(size: 11, weight: .medium))
        }.foregroundStyle(.secondary).frame(width: 65)
    }
}

struct OracleIntegrationsSheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Image(systemName: "link").font(.system(size: 36, weight: .light))
                Text("No connections").font(JournalStyle.heading(26))
            }.foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(JournalStyle.background).navigationTitle("Integrations").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
    }
}
