import SwiftUI

struct DailyReflectionGate: View {
    let record: () -> Void
    var body: some View {
        GeometryReader { geometry in
        ScrollView {
        VStack(spacing: 22) {
            Spacer(minLength: 10)
            ZStack {
                Circle().stroke(Color.primary.opacity(0.06), lineWidth: 1).frame(width: 126, height: 126)
                Circle().fill(JournalStyle.background.opacity(0.65)).frame(width: 102, height: 102)
                Image(systemName: "sun.horizon").font(.system(size: 37, weight: .light))
                    .foregroundStyle(DiscoveryStyle.green)
            }.accessibilityHidden(true)
            VStack(spacing: 12) {
                Text("Daily Reflection").font(JournalStyle.heading(36)).tracking(-1)
                Text("Make a little space for your own day.")
                    .font(.system(size: 16, weight: .medium)).multilineTextAlignment(.center)
                Text("“Before you step into everyone else's story, spend a moment with your own.”")
                    .font(.system(size: 16, design: .serif)).italic().lineSpacing(5)
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
            }
            Spacer(minLength: 12)
            Image(systemName: "arrow.down").font(.system(size: 28, weight: .ultraLight))
                .foregroundStyle(.secondary).accessibilityHidden(true)
            Button(action: record) {
                HStack(spacing: 11) {
                    Image(systemName: "record.circle").font(.system(size: 23, weight: .regular))
                    Text("Daily reflection").font(.system(size: 17, weight: .semibold))
                }.frame(maxWidth: .infinity).frame(minHeight: 58)
                    .foregroundStyle(JournalStyle.background)
                    .background(Color.primary, in: Capsule())
            }.buttonStyle(.plain).accessibilityIdentifier("daily-reflection.begin")
                .accessibilityHint("Record and save today's reflection to open your feed. A private reflection counts too.")
            Text("Just for you, or shared with your tribes. You choose.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Spacer(minLength: 4)
        }.padding(.horizontal, 30).padding(.vertical, 18)
            .frame(maxWidth: .infinity).frame(minHeight: geometry.size.height)
        }.scrollIndicators(.hidden)
        }.background(JournalStyle.background.opacity(0.65))
            .accessibilityElement(children: .contain).accessibilityIdentifier("daily-reflection.gate")
    }
}
