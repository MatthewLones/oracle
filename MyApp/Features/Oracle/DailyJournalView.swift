import SwiftUI

struct DailyJournalDayView: View {
    let personID: String
    let day: DailyJournalDay
    var onReadMore: (() -> Void)? = nil
    @Environment(AppStore.self) private var store
    @State private var source: SourceReference?
    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(day.date.formatted(.dateTime.month(.wide).day())).font(JournalStyle.heading(27)).tracking(-0.5)
                if day.demo {
                    Text("Demo").font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                        .padding(.horizontal, 7).padding(.vertical, 4).background(JournalStyle.field, in: Capsule())
                }
                Spacer()
                if day.pending { ProgressView().controlSize(.small) }
                if day.failed {
                    Button { store.journal.retry(ownerID: personID, on: day.date, store: store) } label: {
                        Image(systemName: "arrow.clockwise").frame(width: 32, height: 32)
                    }.buttonStyle(.plain).accessibilityLabel("Retry this journal day")
                }
            }
            ForEach(onReadMore == nil ? day.bullets : Array(day.bullets.prefix(1))) { bullet in
                Button { source = bullet.reference } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Circle().fill(DiscoveryStyle.forest).frame(width: 5, height: 5).padding(.top, 9)
                        VStack(alignment: .leading, spacing: 8) {
                            Text(bullet.text).font(.system(size: 16)).lineSpacing(4).multilineTextAlignment(.leading)
                                .lineLimit(onReadMore == nil ? nil : 2)
                            HStack(spacing: 5) {
                                Image(systemName: "play.fill").font(.system(size: 8))
                                Text(RecordingDuration.label(bullet.reference.seconds)).font(.system(size: 11, weight: .medium)).monospacedDigit()
                            }.foregroundStyle(DiscoveryStyle.forest)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("journal.bullet.\(bullet.id)")
            }
            if let onReadMore, !day.bullets.isEmpty {
                Button("… Read more", action: onReadMore).font(.system(size: 13, weight: .medium))
                    .buttonStyle(.plain).padding(.vertical, 6).accessibilityIdentifier("journal.more.\(day.id)")
            }
            if day.bullets.isEmpty {
                Text(day.failed ? "Journal pending" : day.pending ? "Building your journal…" : "No reflections to summarize.")
                    .font(.system(size: 13)).foregroundStyle(.secondary)
            }
        }.padding(.horizontal, 24).padding(.vertical, 12)
            .accessibilityElement(children: .contain).accessibilityIdentifier("journal.day.\(day.id)")
            .sheet(item: $source) { reference in SourceRecordingView(reference: reference).journalSheet() }
    }
}
