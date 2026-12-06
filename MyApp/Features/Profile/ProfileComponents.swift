import SwiftUI

/// Shared identity treatment for profiles and newly revealed Discovery people.
struct ProfileIdentityHeader: View {
    let person: Person
    var isOwner = false
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 18) {
                ProfilePhotoAvatar(person: person, size: 86, canEdit: isOwner)
                VStack(alignment: .leading, spacing: 5) {
                    Text(person.username).font(JournalStyle.heading(36)).tracking(-1.2)
                        .lineLimit(1).minimumScaleFactor(0.5).accessibilityAddTraits(.isHeader)
                    Text(person.name).font(.system(size: 16)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 16) {
                if let age = person.age {
                    Label(String(age), systemImage: "birthday.cake")
                        .accessibilityLabel("Age \(age)").accessibilityIdentifier("profile-age-value")
                }
            }.font(.system(size: 14)).foregroundStyle(.secondary)
        }
    }
}

/// Lightweight illustrated cover. The original rig and assets are preserved.
struct CartoonBookCover: View {
    let person: Person
    private var name: String { person.name.split(separator: " ").first.map(String.init) ?? person.name }
    private let ink = Color(red: 0.17, green: 0.27, blue: 0.21)
    var body: some View {
        VStack(spacing: 17) {
            ZStack {
                Ellipse().fill(ink.opacity(0.12)).frame(width: 215, height: 25).blur(radius: 9).offset(y: 122)
                RoundedRectangle(cornerRadius: 14).fill(Color(red: 0.87, green: 0.82, blue: 0.69))
                    .frame(width: 175, height: 232).rotationEffect(.degrees(7)).offset(x: 7, y: 8)
                RoundedRectangle(cornerRadius: 13).fill(Color(red: 0.98, green: 0.95, blue: 0.86))
                    .frame(width: 178, height: 229).rotationEffect(.degrees(4)).offset(x: 3, y: 4)
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 14).fill(ink)
                    RoundedRectangle(cornerRadius: 14).stroke(ink.opacity(0.45), lineWidth: 2)
                    Rectangle().fill(.black.opacity(0.15)).frame(width: 17).padding(.leading, 3)
                    VStack(spacing: 18) {
                        VStack(spacing: 5) {
                            Text("THE BOOK OF").font(.system(size: 9, weight: .semibold)).tracking(2.1)
                            Text(name).font(JournalStyle.heading(30)).lineLimit(1).minimumScaleFactor(0.6)
                        }
                        Capsule().frame(width: 32, height: 1)
                        Text("a life, unfolding").font(.system(size: 11, design: .serif)).italic()
                    }.foregroundStyle(Color(red: 0.94, green: 0.86, blue: 0.65))
                        .padding(.leading, 25).padding(.trailing, 15).frame(maxWidth: .infinity)
                    RoundedRectangle(cornerRadius: 6).stroke(Color(red: 0.93, green: 0.84, blue: 0.64).opacity(0.4), lineWidth: 1)
                        .padding(11).padding(.leading, 11)
                }.frame(width: 181, height: 236).rotationEffect(.degrees(-4))
            }.frame(height: 275)
            HStack(spacing: 6) {
                Text("Open the book").font(.system(size: 13, weight: .medium))
                Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold))
            }.foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity).padding(.top, 10).padding(.bottom, 21)
            .background(JournalStyle.surface.opacity(0.45), in: RoundedRectangle(cornerRadius: 30))
            .contentShape(RoundedRectangle(cornerRadius: 30))
    }
}

struct ProfileLifeTimeline: View {
    let personID: String
    @Environment(AppStore.self) private var store
    @State private var position = 0.0
    private var posts: [JournalPhoto] { store.photos(for: personID).filter { store.canView($0) }.sorted { $0.date < $1.date } }
    private var selected: JournalPhoto? {
        guard !posts.isEmpty else { return nil }
        return posts[min(posts.count - 1, max(0, Int(position.rounded())))]
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let selected {
                VStack(spacing: 7) {
                    HStack {
                        Text(posts.first?.date.formatted(.dateTime.year()) ?? "")
                        Spacer()
                        Text(selected.date.formatted(.dateTime.month(.abbreviated).day().year()))
                        Spacer()
                        Text(Date().formatted(.dateTime.year()))
                    }.font(.system(size: 10, weight: .medium)).monospacedDigit().foregroundStyle(.secondary)
                    Slider(value: $position, in: 0...Double(max(1, posts.count - 1)), step: 1)
                        .tint(Color(red: 0.22, green: 0.37, blue: 0.28)).disabled(posts.count < 2)
                        .accessibilityLabel("Life timeline")
                        .accessibilityValue(selected.date.formatted(date: .abbreviated, time: .omitted))
                        .accessibilityIdentifier("profile.timeline.scrubber")
                }
                NavigationLink {
                    SourceRecordingView(reference: SourceReference(postID: selected.id))
                } label: {
                    HStack(spacing: 14) {
                        MediaThumbnail(photo: selected).frame(width: 80, height: 96).clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 13))
                        VStack(alignment: .leading, spacing: 6) {
                            Text(ProfileBookContents.sourceTitle(selected, context: store.postContext(for: selected.id)))
                                .font(.system(size: 16, weight: .medium)).multilineTextAlignment(.leading)
                            Text(selected.date.formatted(.dateTime.month(.wide).day().year()))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.right").font(.system(size: 13)).foregroundStyle(.secondary)
                    }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 22))
                }.buttonStyle(.plain).accessibilityIdentifier("profile.timeline.source")
            } else {
                Text("No saved moments")
                    .font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 20)
            }
        }.padding(.vertical, 7).accessibilityElement(children: .contain).accessibilityIdentifier("profile.timeline")
            .onChange(of: posts.count) { _, count in position = min(position, Double(max(0, count - 1))) }
    }
}
