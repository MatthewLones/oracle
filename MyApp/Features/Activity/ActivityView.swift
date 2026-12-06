import SwiftUI

private enum ActivityFilter: String, CaseIterable {
    case all = "All", comments = "Comments", likes = "Likes", requests = "Requests"
}

struct ActivityView: View {
    @Environment(AppStore.self) private var store
    @State private var filter: ActivityFilter = .all
    @State private var inviting = false
    @State private var commentPhoto: JournalPhoto?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PageHeading("Activity").padding(.bottom, 6)
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(ActivityFilter.allCases, id: \.self) { item in
                            Button { filter = item } label: {
                                Text(item.rawValue).font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(filter == item ? JournalStyle.background : Color.primary)
                                    .padding(.horizontal, 17).padding(.vertical, 10)
                                    .background(filter == item ? Color.primary : JournalStyle.field, in: Capsule())
                            }.buttonStyle(.plain).accessibilityAddTraits(filter == item ? .isSelected : [])
                        }
                    }.padding(.horizontal, 16)
                }.scrollIndicators(.hidden)
                VStack(alignment: .leading, spacing: 26) {
                    if filter == .all {
                        if let person = store.friends.first {
                            Button { inviting = true } label: {
                                activityRow(person) {
                                    Text("\(person.username) ").bold() + Text("6d").foregroundColor(.secondary)
                                    Text("\(person.name) is part of your Tribe.")
                                }
                            }.buttonStyle(.plain)
                        }
                    }
                    if filter == .all || filter == .requests {
                        ForEach(store.friends) { person in
                            NavigationLink { PersonDetailView(personID: person.id) } label: {
                                activityRow(person) {
                                    Text("\(person.username) ").bold() + Text("6d").foregroundColor(.secondary)
                                    Text("sent you a friend request.")
                                }
                            }.buttonStyle(.plain)
                        }
                        ForEach(store.suggestions.filter { store.state.requestedPersonIDs.contains($0.id) }) { person in
                            activityRow(person) {
                                Text(person.username).bold()
                                Text("Your friend request is pending.")
                            }
                        }
                    }
                    if filter == .all || filter == .comments {
                        ForEach(store.state.comments.reversed()) { comment in
                            if let person = store.person(comment.authorID), let photo = store.photo(comment.photoID) {
                                Button { commentPhoto = photo } label: {
                                    activityRow(person) {
                                        Text(person.username).bold()
                                        Text("commented: \(comment.text)")
                                    }
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    if filter == .all || filter == .likes {
                        ForEach(store.state.seed.photos.filter { store.state.likedPhotoIDs.contains($0.id) && store.canView($0) }) { photo in
                            Button { commentPhoto = photo } label: {
                                HStack(spacing: 16) {
                                    Image(systemName: "heart.fill").font(.system(size: 25)).frame(width: 44, height: 44)
                                    Text("You liked \(store.person(photo.ownerID)?.username ?? "a friend")'s photo.")
                                        .font(.system(size: 15))
                                    Spacer()
                                }
                            }.buttonStyle(.plain)
                        }
                    }
                    if isEmpty {
                        ContentUnavailableView("You're all caught up", systemImage: filter == .likes ? "heart" : "bubble.left",
                                               description: Text("New activity will appear here."))
                    }
                }.padding(.horizontal, 16).padding(.top, 22)
            }.padding(.bottom, 24)
        }.scrollIndicators(.hidden)
            .sheet(item: $commentPhoto) { photo in CommentsSheet(photoID: photo.id).journalSheet() }
            .sheet(isPresented: $inviting) { InviteSheet().journalSheet() }
            .sensoryFeedback(.selection, trigger: filter) { _, _ in store.state.hapticsEnabled }
    }

    private var isEmpty: Bool {
        (filter == .comments && store.state.comments.isEmpty)
            || (filter == .likes && store.state.likedPhotoIDs.isEmpty)
            || (filter == .requests && store.friends.isEmpty && store.state.requestedPersonIDs.isEmpty)
    }

    private func activityRow<Content: View>(_ person: Person, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 16) {
            AvatarView(person: person, size: 44)
            VStack(alignment: .leading, spacing: 4, content: content).font(.system(size: 15))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

