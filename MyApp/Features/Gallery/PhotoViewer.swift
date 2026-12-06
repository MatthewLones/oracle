import SwiftUI

struct CommentsSheet: View {
    let photoID: String
    @Environment(AppStore.self) private var store
    @State private var draft = ""
    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Comments")
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        ForEach(store.comments(for: photoID)) { comment in
                            HStack(alignment: .top, spacing: 12) {
                                if let author = store.person(comment.authorID) { AvatarView(person: author, size: 32) }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(store.person(comment.authorID)?.username ?? "You").font(.system(size: 14, weight: .semibold))
                                    Text(comment.text).font(.system(size: 15)).textSelection(.enabled)
                                }
                            }.id(comment.id)
                        }
                        if store.comments(for: photoID).isEmpty {
                            ContentUnavailableView("Start the conversation", systemImage: "bubble.left",
                                                   description: Text("Leave a little love."))
                        }
                    }.padding(16)
                }.scrollDismissesKeyboard(.interactively)
                    .onChange(of: store.comments(for: photoID).count) { _, _ in
                        if let last = store.comments(for: photoID).last { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
            }
            HStack(spacing: 12) {
                AvatarView(person: store.me, size: 32)
                TextField("Add a comment…", text: $draft, axis: .vertical).lineLimit(1...4)
                    .accessibilityIdentifier("comment-input")
                Button {
                    store.addComment(draft, to: photoID); draft = ""
                } label: { Image(systemName: "arrow.up.circle.fill").font(.system(size: 30)) }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("Post comment").accessibilityIdentifier("post-comment")
            }.padding(16).background(JournalStyle.surface)
        }.sensoryFeedback(.impact(weight: .light), trigger: store.comments(for: photoID).count) { _, _ in store.state.hapticsEnabled }
    }
}

