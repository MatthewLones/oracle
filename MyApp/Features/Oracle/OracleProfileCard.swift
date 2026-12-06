import SwiftUI

struct OracleProfileCard: View {
    let person: Person
    var recordings: [JournalPhoto] = []
    var recordedSeconds = 0.0
    var inset: CGFloat = 16
    var onSettings: () -> Void = {}
    var onQuestions: (() -> Void)? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showingStatistics = false
    private var isMe: Bool { person.id == store.me.id }
    var body: some View {
        ZStack {
            VStack(alignment: .leading, spacing: 20) {
                identity
                contacts
                if isMe { actions }
            }.padding(.vertical, 22).frame(maxWidth: .infinity, minHeight: isMe ? 285 : 245)
                .background(.white, in: RoundedRectangle(cornerRadius: 28))
                .modifier(DiscoveryFlipFace(angle: showingStatistics ? 180 : 0)).accessibilityHidden(showingStatistics)
                .allowsHitTesting(!showingStatistics)
            VStack(spacing: 22) {
                statistic("Total recordings", value: String(recordings.count), identifier: "count")
                statistic("Minutes recorded", value: (recordedSeconds / 60).formatted(.number.precision(.fractionLength(0...1))), identifier: "minutes")
                statistic("Reflection streak", value: String(store.reflections.profileStreak(for: person.id).count), identifier: "streak")
            }.padding(.horizontal, 24)
                .padding(.vertical, 22).frame(maxWidth: .infinity, minHeight: isMe ? 285 : 245)
                .background(.white, in: RoundedRectangle(cornerRadius: 28))
                .modifier(DiscoveryFlipFace(angle: showingStatistics ? 180 : 0, back: true)).accessibilityHidden(!showingStatistics || !isMe)
                .allowsHitTesting(showingStatistics)
        }.frame(maxWidth: .infinity, minHeight: isMe ? 285 : 245)
            .contentShape(RoundedRectangle(cornerRadius: 28))
            .shadow(color: .black.opacity(0.09), radius: 16, x: 0, y: 7)
            .padding(.horizontal, inset)
            .onTapGesture { if isMe { flipCard() } }
            .accessibilityElement(children: .contain).accessibilityIdentifier("profile.card")
            .accessibilityValue(showingStatistics ? "Statistics" : "Profile")
            .accessibilityActions {
                if isMe { Button(showingStatistics ? "Show profile" : "Show statistics") { flipCard() } }
            }
    }
    private func statistic(_ title: String, value: String, identifier: String) -> some View {
        HStack {
            Text(title).font(.system(size: 15)).foregroundStyle(.gray)
            Spacer()
            Text(value).font(JournalStyle.heading(34)).foregroundStyle(.black)
                .accessibilityIdentifier("profile.statistics.\(identifier)")
        }
    }
    private func flipCard() {
        withAnimation(reduceMotion ? nil : .spring(response: 0.78, dampingFraction: 0.78)) { showingStatistics.toggle() }
    }
    private var identity: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 3) {
                Text(person.username).font(JournalStyle.heading(43)).tracking(-1.3).foregroundStyle(.black)
                    .lineLimit(1).minimumScaleFactor(0.5).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("profile.username")
                Text(person.name).font(.system(size: 14)).foregroundStyle(.gray)
            }
            Spacer(minLength: 0)
            VStack(spacing: 8) {
                ProfilePhotoAvatar(person: person, size: 64)
                ProfileStreakBadge(personID: person.id)
            }
        }.padding(.horizontal, 20)
    }
    private var contacts: some View {
        let details = OraclePublicProfileData.contacts(for: person)
        return VStack(alignment: .leading, spacing: 6) {
            contact("Instagram", symbol: "camera", value: details.instagram, url: socialURL(details.instagram, base: "https://www.instagram.com/"))
            contact("Snapchat", symbol: "bubble", value: details.snapchat, url: socialURL(details.snapchat, base: "https://www.snapchat.com/add/"))
            contact("Phone number", symbol: "phone", value: details.phone, url: phoneURL)
        }.padding(.horizontal, 20)
    }
    private func contact(_ title: String, symbol: String, value: String?, url: URL?) -> some View {
        let label = HStack(spacing: 7) {
            Group {
                if title == "Instagram" { Image("InstagramGlyph").resizable().scaledToFit().frame(width: 18, height: 18) }
                else if title == "Snapchat" { Image("SnapchatGlyph").resizable().scaledToFit().frame(width: 20, height: 20) }
                else { Image(systemName: symbol).font(.system(size: 16)) }
            }.frame(width: 20, height: 20).accessibilityHidden(true)
            Text(value ?? title).font(.system(size: 15)).lineLimit(1)
        }.frame(minHeight: 20).foregroundStyle(value == nil ? Color.gray : Color.black)
        return Group {
            if let url { Link(destination: url) { label }.accessibilityLabel("\(title): \(value ?? "")") }
            else { label }
        }.accessibilityIdentifier("profile.contact.\(title == "Phone number" ? "phone" : title.lowercased())")
    }
    private func socialURL(_ handle: String?, base: String) -> URL? {
        guard let handle, !handle.isEmpty else { return nil }
        let name = handle.trimmingCharacters(in: CharacterSet(charactersIn: "@"))
        return URL(string: base)?.appendingPathComponent(name)
    }
    private var phoneURL: URL? {
        let number = OraclePublicProfileData.contacts(for: person).phone
        let digits = number.filter { $0.isNumber || $0 == "+" }
        return digits.isEmpty ? nil : URL(string: "tel:\(digits)")
    }
    private var actions: some View {
        HStack(spacing: 8) {
            ShareLink(item: profileURL(for: person)) {
                Text("Share Profile").font(.system(size: 15, weight: .semibold))
                    .frame(width: 184, height: 38)
                    .foregroundStyle(.black).overlay(Capsule().stroke(.black, lineWidth: 1)).contentShape(Capsule())
            }.buttonStyle(.plain).accessibilityIdentifier("profile.share")
            if isMe {
                if let onQuestions {
                    Button(action: onQuestions) {
                        Image(systemName: "questionmark.bubble").font(.system(size: 19)).frame(width: 46, height: 38)
                            .foregroundStyle(.black).overlay(Capsule().stroke(.black, lineWidth: 1))
                    }.buttonStyle(.plain).accessibilityLabel("Your questions").accessibilityIdentifier("profile.questions")
                }
                Button(action: onSettings) {
                    Image(systemName: "gearshape").font(.system(size: 21)).frame(width: 46, height: 38)
                        .foregroundStyle(.black).overlay(Capsule().stroke(.black, lineWidth: 1)).contentShape(Capsule())
                }.buttonStyle(.plain).accessibilityLabel("Settings").accessibilityIdentifier("settings")
            }
        }.frame(maxWidth: .infinity).padding(.horizontal, 20)
    }
}
