import SwiftUI

struct JournalBookView: View {
    let personID: String
    var suppliedPerson: Person? = nil
    @Environment(AppStore.self) private var store
    private var person: Person { store.person(personID) ?? suppliedPerson ?? store.me }
    // Filtering happens before prose is assembled, so restricted facts cannot
    // leak through a summary or chapter title with only its link hidden.
    private var sources: [JournalPhoto] { store.bookPhotos(for: personID).sorted { $0.date < $1.date } }
    private var chapters: [ProfileBookChapter] { ProfileBookContents.chapters(sources: sources) }
    private var contexts: [String: PostContext] {
        Dictionary(sources.compactMap { source in
            store.postContext(for: source.id).map { (source.id, $0) }
        }, uniquingKeysWith: { first, _ in first })
    }
    private var highlights: [SummaryBullet] {
        Array(sources.reversed().flatMap { source in
            SampleSummaryCatalog.bullets(for: source).filter { $0.reference.postID == source.id }
        }.prefix(3))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                introduction
                if let first = sources.first {
                    VStack(alignment: .leading, spacing: 12) {
                        sectionLabel("A PLACE TO BEGIN")
                        sourceLink(first, prominent: true)
                    }
                }
                VStack(alignment: .leading, spacing: 15) {
                    HStack {
                        sectionLabel("CHAPTERS")
                        Spacer()
                        Text(String(format: "%02d", chapters.count)).font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(chapters.enumerated()), id: \.element.id) { index, chapter in
                        NavigationLink {
                            ProfileBookChapterView(person: person, chapterID: chapter.id)
                        } label: {
                            HStack(alignment: .center, spacing: 16) {
                                Text(String(format: "%02d", index + 1)).font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(.secondary).frame(width: 26)
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(chapter.title).font(JournalStyle.heading(27)).tracking(-0.6)
                                    Text(chapter.caption).font(.system(size: 12)).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 4)
                                Image(systemName: "arrow.right").font(.system(size: 14, weight: .light))
                            }.padding(.vertical, 18).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityIdentifier("book.chapter.\(chapter.id)")
                        Rectangle().fill(JournalStyle.line).frame(height: 1)
                    }
                    if chapters.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("An open chapter.").font(JournalStyle.heading(30))
                            Text(personID == store.me.id
                                 ? "Reflections, notes and answers you choose for your book will collect here."
                                 : "No chapters have been shared with you yet.")
                                .font(.system(size: 16, design: .serif)).foregroundStyle(.secondary).lineSpacing(5)
                        }.padding(.vertical, 25)
                    }
                }
                HStack(spacing: 8) {
                    Image(systemName: "quote.opening")
                    Text("Every story begins with a moment kept.")
                }.font(.system(size: 14, design: .serif)).italic().foregroundStyle(.secondary)
                    .padding(.top, 12)
            }.padding(.horizontal, 28).padding(.top, 20).padding(.bottom, 100)
                .frame(maxWidth: 640, alignment: .leading).frame(maxWidth: .infinity)
        }.scrollIndicators(.hidden)
            .background(bookPaper)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                LinearGradient(colors: [bookPaper.opacity(0), bookPaper], startPoint: .top, endPoint: .bottom)
                    .frame(height: 30).allowsHitTesting(false).accessibilityHidden(true)
            }
            .navigationTitle("The book of \(person.name.split(separator: " ").first.map(String.init) ?? person.name)")
            .navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
            .toolbarBackground(bookPaper, for: .navigationBar)
            .accessibilityIdentifier("book-transcripts")
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                sectionLabel("A LIFE, UNFOLDING")
                Spacer()
            }
            Text(person.name).font(JournalStyle.heading(43)).tracking(-1.2)
            Text(ProfileBookContents.summary(person: person, sources: sources, contexts: contexts))
                .font(.system(size: 19, design: .serif)).lineSpacing(7)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(highlights) { highlight in
                NavigationLink {
                    SourceRecordingView(reference: highlight.reference)
                } label: {
                    VStack(alignment: .leading, spacing: 9) {
                        Text(highlight.text).font(.system(size: 18, design: .serif)).lineSpacing(6)
                            .multilineTextAlignment(.leading)
                        Label("Hear this moment · \(ProfileBookContents.timestamp(highlight.reference.seconds))", systemImage: "arrow.up.right")
                            .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("book.highlight.\(highlight.id)")
            }
            Text(personID == store.me.id ? "Your edition · the moments you choose to keep" : "Shared edition · the moments shared with you")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title).font(.system(size: 10, weight: .semibold)).tracking(2.2).foregroundStyle(.secondary)
    }

    private func sourceLink(_ source: JournalPhoto, prominent: Bool) -> some View {
        NavigationLink {
            SourceRecordingView(reference: SourceReference(postID: source.id))
                .accessibilityElement(children: .contain).accessibilityIdentifier("book-recording-player")
        } label: {
            BookSourceRow(source: source, context: contexts[source.id], prominent: prominent)
        }.buttonStyle(.plain).accessibilityIdentifier("book-recording.\(source.id)")
            .accessibilityHint("Open the original moment")
    }
}

private var bookPaper: Color { Color(uiColor: .secondarySystemBackground) }

struct ProfileBookChapter: Identifiable, Equatable {
    let id: String
    let title: String
    let sources: [JournalPhoto]
    var caption: String { "\(sources.count) \(sources.count == 1 ? "moment" : "moments") · in their own words" }
}

/// A deterministic source compiler for this first edition. It describes only
/// known source metadata, never claims to have inferred a person's life story.
/// A future narrative service can add verified blocks with source references.
enum ProfileBookContents {
    static func chapters(sources: [JournalPhoto]) -> [ProfileBookChapter] {
        let calendar = JournalCalendar.calendar
        let groups = Dictionary(grouping: sources) { source in
            calendar.dateInterval(of: .month, for: source.date)?.start ?? calendar.startOfDay(for: source.date)
        }
        return groups.keys.sorted().map { start in
            ProfileBookChapter(id: String(Int(start.timeIntervalSince1970)),
                               title: start.formatted(.dateTime.month(.wide).year()),
                               sources: (groups[start] ?? []).sorted { $0.date < $1.date })
        }
    }

    static func summary(person: Person, sources: [JournalPhoto], contexts: [String: PostContext]) -> String {
        let firstName = person.name.split(separator: " ").first.map(String.init) ?? person.name
        guard !sources.isEmpty else {
            return "A story is more than a profile. This is a place for \(firstName)'s reflections, questions and everyday moments, gathered over time and told in their own words."
        }
        let answers = sources.filter { contexts[$0.id]?.questionID != nil }.count
        let reflections = sources.filter { source in
            contexts[source.id].map { $0.purpose == .dailyReflection && $0.questionID == nil } ?? source.isReflection
        }.count
        let ordinary = max(0, sources.count - answers - reflections)
        var pieces: [String] = []
        if reflections > 0 { pieces.append("\(reflections) daily \(reflections == 1 ? "reflection" : "reflections")") }
        if answers > 0 { pieces.append("\(answers) \(answers == 1 ? "question answered" : "questions answered")") }
        if ordinary > 0 { pieces.append("\(ordinary) other saved \(ordinary == 1 ? "moment" : "moments")") }
        let list = pieces.formatted(.list(type: .and))
        let dates = sources.sorted { $0.date < $1.date }
        let range = dates.first!.date.formatted(.dateTime.month(.wide).year())
        return "\(firstName)'s story begins here with \(list), collected since \(range). These chapters hold the original moments: a chance to listen, understand and return to what was actually said."
    }

    static func sourceTitle(_ source: JournalPhoto, context: PostContext?) -> String {
        if let question = context?.questionText, !question.isEmpty { return question }
        if let purpose = context?.purpose { return purpose.title }
        if source.isReflection { return "Daily reflection" }
        switch source.kind { case .photo: return "A moment kept"; case .video: return "Video journal"; case .audio: return "Voice journal" }
    }

    static func timestamp(_ seconds: Double) -> String {
        let safe = seconds.isFinite ? max(0, min(seconds, 359_999)) : 0
        let total = Int(safe)
        return "\(total / 60):\(String(format: "%02d", total % 60))"
    }
}

private struct ProfileBookChapterView: View {
    let person: Person
    let chapterID: String
    @Environment(AppStore.self) private var store
    private var chapter: ProfileBookChapter? {
        ProfileBookContents.chapters(sources: store.bookPhotos(for: person.id)).first { $0.id == chapterID }
    }
    var body: some View {
        ScrollView {
            if let chapter {
                VStack(alignment: .leading, spacing: 26) {
                    Text("A CHAPTER OF \(person.name.uppercased())").font(.system(size: 9, weight: .semibold)).tracking(2)
                        .foregroundStyle(.secondary)
                    Text(chapter.title).font(JournalStyle.heading(43)).tracking(-1.2)
                    Text("\(chapter.sources.count) \(chapter.sources.count == 1 ? "moment belongs" : "moments belong") to this chapter. The recordings and memories below are the source of this part of the story.")
                        .font(.system(size: 19, design: .serif)).lineSpacing(7)
                    ForEach(chapter.sources) { source in
                        VStack(alignment: .leading, spacing: 12) {
                            Text(source.date.formatted(.dateTime.month(.wide).day().year()))
                                .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                            if let question = store.postContext(for: source.id)?.questionText, !question.isEmpty {
                                Text(question).font(.system(size: 23, design: .serif)).lineSpacing(5)
                            }
                            ForEach(SampleSummaryCatalog.bullets(for: source).filter { $0.reference.postID == source.id }) { bullet in
                                VStack(alignment: .leading, spacing: 9) {
                                    Text(bullet.text).font(.system(size: 18, design: .serif)).lineSpacing(7)
                                        .fixedSize(horizontal: false, vertical: true)
                                    NavigationLink {
                                        SourceRecordingView(reference: bullet.reference)
                                    } label: {
                                        Label("Original source · \(ProfileBookContents.timestamp(bullet.reference.seconds))", systemImage: "arrow.up.right")
                                            .font(.system(size: 12, weight: .medium))
                                    }.buttonStyle(.plain).accessibilityIdentifier("book.citation.\(bullet.id)")
                                }
                            }
                            NavigationLink {
                                SourceRecordingView(reference: SourceReference(postID: source.id))
                                    .accessibilityElement(children: .contain).accessibilityIdentifier("book-recording-player")
                            } label: {
                                BookSourceRow(source: source, context: store.postContext(for: source.id), prominent: false)
                            }.buttonStyle(.plain).accessibilityIdentifier("book.source.\(source.id)")
                            Rectangle().fill(JournalStyle.line).frame(height: 1).padding(.top, 12)
                        }
                    }
                }.padding(.horizontal, 28).padding(.top, 24).padding(.bottom, 80)
                    .frame(maxWidth: 640, alignment: .leading).frame(maxWidth: .infinity)
            } else {
                ContentUnavailableView("Chapter unavailable", systemImage: "book.closed", description: Text("The sources for this chapter are no longer available in this edition."))
                    .padding(.top, 70)
            }
        }.background(bookPaper).scrollIndicators(.hidden)
            .navigationTitle(chapter?.title ?? "Chapter").navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar).toolbarBackground(bookPaper, for: .navigationBar)
            .accessibilityIdentifier("book.chapter.reader")
    }
}

private struct BookSourceRow: View {
    let source: JournalPhoto
    let context: PostContext?
    var prominent = false
    var body: some View {
        HStack(spacing: 14) {
            if prominent {
                MediaThumbnail(photo: source).frame(width: 60, height: 75).clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            } else {
                Image(systemName: source.kind == .photo ? "photo" : source.kind == .audio ? "waveform" : "play.fill")
                    .font(.system(size: 16)).frame(width: 36, height: 40)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(ProfileBookContents.sourceTitle(source, context: context))
                    .font(.system(size: 15, weight: .medium)).lineLimit(3).multilineTextAlignment(.leading)
                Text("Original · \(source.date.formatted(.dateTime.month(.abbreviated).day()))")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 2)
            Image(systemName: "arrow.up.right").font(.system(size: 13)).foregroundStyle(.secondary)
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 18))
            .contentShape(RoundedRectangle(cornerRadius: 18))
    }
}

/// Temporary prose is deliberately view-only: it never writes invented transcripts into a recording.
enum JournalTranscript {
    static func paragraphs(for recordingIndex: Int) -> [String] {
        (0..<10).map { prose[(recordingIndex * 5 + $0) % prose.count] }
    }

    private static let prose = [
        "I left a little earlier this morning and walked the long way along the water. It was cold enough that I kept my hands in my pockets, but the light was beautiful. There were a few people out with their dogs and someone was carrying two coffees very carefully across the street. I keep thinking that I should make more room for mornings like this, when nothing particularly remarkable happens and I still come home feeling better.",
        "We ended up sitting in the kitchen for much longer than we planned. Everyone had somewhere to go, but nobody wanted to be the first person to get up. We talked about the trip, then about a restaurant we used to visit, then about absolutely nothing. I don't remember the exact conversation anymore. I do remember how nice it felt to have everyone in the same room.",
        "Today was mostly ordinary work. I made a list, ignored half of it, and spent too long trying to get one small thing right. After lunch I finally stopped looking at the same problem and went outside for twenty minutes. When I came back, the answer seemed obvious. I wish I could remember that a break is sometimes part of the work instead of something I need to earn first.",
        "I called home on the walk back. The conversation drifted between groceries, the weather, and who's coming over on Sunday. I liked hearing the familiar sounds in the background. Someone opened a cupboard, the dog started barking, and there was a brief argument about where the good scissors had gone. It made the distance feel smaller for a while.",
        "The afternoon disappeared at the coffee shop. I brought a book and read maybe six pages because I kept looking up. A person at the next table was drawing in a tiny notebook, and two friends near the window were laughing so hard they had to stop talking. I had nowhere else I needed to be for an hour. That's probably the part I want to remember.",
        "We made dinner from whatever was left in the fridge. It wasn't a recipe, and at one point we were both pretty sure it wouldn't work, but it turned out well. I put music on and we cleaned while everything cooked. There is something reassuring about doing the smallest possible things together. Chopping an onion. Finding the missing lid. Setting out two plates.",
        "I found an old photo while looking for something else on my phone. I had forgotten that day completely until I saw it, and then I could remember the train ride and the rain and the terrible sandwich we bought at the station. We look younger than I expected. I wonder which parts of today I'll forget until something small brings them back.",
        "The evening walk was quieter than usual. Most of the shops had closed, and the pavement was still wet from the afternoon. I took the street with the big trees even though it adds a few minutes. One window had a warm light and a plant pressed right up against the glass. I thought about how many little lives are happening all around me that I'll never know anything about.",
        "I met a friend I hadn't seen in a while. At first we did the usual catch-up, trying to fit a few months into a few sentences. Eventually we stopped summarizing and just talked. By the time we left, it felt like no time had passed. We said we should do this more often, and I actually put a day in the calendar this time.",
        "There wasn't a big ending to the day. I folded some laundry, answered a message, and opened the window for a few minutes because the room felt too warm. Tomorrow's clothes are on the chair. I can hear someone walking upstairs. I'm tired in a good way, and I don't feel like turning this into a lesson. It was a day, and I'm glad I kept a piece of it.",
        "I tried a different route today and found a small park I'd somehow walked past a hundred times. There was one bench in the sun, so I sat down. I didn't listen to anything or take my phone out. A kid was learning to ride a bike nearby, doing the same short stretch over and over while someone jogged behind. Eventually they made it all the way to the corner.",
        "The conversation at lunch stayed with me. We were talking about where we thought we'd be by now, and how none of it has happened in quite the order we imagined. I don't think either of us was unhappy about that. It was more a surprise. There are things in my life now that I couldn't have put on a list a few years ago, and they're some of my favorite things.",
        "I recorded this because I know how easily the small details disappear. The mug with the chipped handle. The song that came on while we were driving. The way the room went quiet when everyone finally started eating. None of it would make a very interesting story on its own, but together it feels like a real picture of being here.",
        "We went out without much of a plan and somehow spent the entire afternoon wandering. There was a secondhand shop with a shelf of postcards, a bakery that smelled better than anything we bought, and a corner where we stopped to decide which way to go. We picked the longer way. By the time we got home, my feet hurt and I was hungry again.",
        "I was a little distracted all day, thinking about something that probably doesn't need as much attention as I've been giving it. Writing it down helped. So did getting out of the house and doing an errand with a very clear beginning and end. Buy the thing. Walk home. Put it away. Sometimes it helps to have a problem that small.",
        "The sky changed while we were talking on the steps. It started bright and pale, then slowly went pink behind the buildings. Nobody pointed it out at first. We just kept talking a little more slowly and looking over the road. When it finally got cold, we stood up at almost the same time. I wish I had recorded a few seconds before this, just to keep the sound of that moment.",
        "I finished the thing I kept putting off. It wasn't nearly as difficult as it had become in my head, which is both a relief and a little annoying. Afterwards I didn't know what to do with the extra space in the afternoon. I made tea and called someone back. It felt good to end the day without carrying that one unfinished thing into tomorrow.",
        "There was a note tucked into the book I borrowed. Just a shopping list, I think, with one line crossed out twice. I left it where it was. I like these accidental signs that someone else has been here before me. A folded corner, a pencilled word, a receipt used as a bookmark. It makes an ordinary object feel a little less ordinary.",
        "We laughed about something so stupid today that I couldn't explain it properly afterwards. Every time one of us tried to tell the story, it became less funny. I suppose some things only make sense when you're actually there. I'm keeping this recording anyway. Maybe hearing my voice will be enough to remember how it felt.",
        "I'm trying to get better at noticing when things are good while they're still happening. Not saving the thought for later, when the day has already turned into a memory. This morning I had a few quiet minutes, a good coffee, and a message from someone I love. Nothing urgent was wrong. I think that deserves to count for quite a lot."
    ]
}
