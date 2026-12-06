import SwiftUI
import UIKit

enum JournalStyle {
    static let headingFontName = "EditorialToday-SemiBold"
    static let pagePadding: CGFloat = 16
    static let surface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 0.12, alpha: 1) : UIColor(white: 0.94, alpha: 1)
    })
    static let field = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 0.15, alpha: 1) : UIColor(white: 0.925, alpha: 1)
    })
    static let background = Color(uiColor: .systemBackground)
    static let line = Color.primary.opacity(0.10)
    static func heading(_ size: CGFloat = 44) -> Font {
        .custom(headingFontName, size: size, relativeTo: .largeTitle)
    }
}

struct PageHeading<Actions: View>: View {
    let title: String
    @ViewBuilder var actions: Actions

    init(_ title: String, @ViewBuilder actions: () -> Actions) {
        self.title = title
        self.actions = actions()
    }
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(title).font(JournalStyle.heading()).tracking(-1.5)
                .lineLimit(1).minimumScaleFactor(0.65).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            actions
        }
        .padding(.horizontal, 16).padding(.top, 22).padding(.bottom, 12)
    }
}

extension PageHeading where Actions == EmptyView {
    init(_ title: String) { self.init(title) { EmptyView() } }
}

struct CircleIconButton: View {
    @Environment(AppStore.self) private var store
    @State private var tapCount = 0
    let symbol: String
    let label: String
    var size: CGFloat = 44
    var filled = false
    var action: () -> Void

    var body: some View {
        Button { tapCount += 1; action() } label: {
            Image(systemName: symbol).font(.system(size: 22, weight: .regular))
                .frame(width: size, height: size)
                .background(filled ? JournalStyle.field : .clear, in: Circle())
                .contentShape(Circle())
        }.buttonStyle(.plain).accessibilityLabel(label)
            .sensoryFeedback(.impact(weight: .light), trigger: tapCount) { _, _ in store.state.hapticsEnabled }
    }
}

struct SearchField: View {
    @Binding var text: String
    var placeholder = "Search"
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").font(.system(size: 21, weight: .medium))
                .foregroundStyle(.tertiary)
            TextField(placeholder, text: $text).font(.system(size: 20))
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .accessibilityIdentifier("search")
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .foregroundStyle(.secondary).accessibilityLabel("Clear search")
            }
        }.padding(.horizontal, 22).frame(minHeight: 54)
            .background(JournalStyle.field, in: RoundedRectangle(cornerRadius: 22))
    }
}

struct AvatarView: View {
    let person: Person
    var size: CGFloat = 44
    var body: some View {
        ZStack {
            Circle().fill(avatarColor)
            if let image = MediaLibrary.shared.image(for: person.avatar) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Text(person.initials).font(.system(size: size * 0.30, weight: .medium)).foregroundStyle(.white)
            }
        }.frame(width: size, height: size).clipShape(Circle())
            .accessibilityLabel(person.name)
    }
    private var avatarColor: Color {
        switch person.id {
        case "erin": .indigo
        case "ella": .green
        default: .gray
        }
    }
}

struct OutlineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 15, weight: .semibold))
            .frame(maxWidth: .infinity).frame(minHeight: 38)
            .background(configuration.isPressed ? JournalStyle.field : .clear, in: Capsule())
            .overlay(Capsule().stroke(.primary, lineWidth: 1))
            .contentShape(Capsule())
    }
}

struct SheetHeader: View {
    let title: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ZStack {
            Text(title).font(.system(size: 18, weight: .semibold)).accessibilityAddTraits(.isHeader)
            HStack { Spacer(); CircleIconButton(symbol: "xmark", label: "Close", filled: false) { dismiss() }
                .overlay(Circle().stroke(JournalStyle.line, lineWidth: 0.5)) }
        }.padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 16)
    }
}

extension View {
    func journalSheet() -> some View {
        self.presentationDetents([.large]).presentationDragIndicator(.visible)
            .presentationCornerRadius(38).presentationBackground(JournalStyle.background)
    }
}

