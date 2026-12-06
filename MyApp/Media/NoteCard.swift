import SwiftUI
import UIKit

/// The same title/body typography is used while editing and in the saved image.
enum NoteTypography {
    static func text(_ text: String, bodySize: CGFloat, scale: CGFloat = 1, foregroundColor: UIColor = .white) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = bodySize * scale * 0.24
        paragraph.paragraphSpacing = bodySize * scale * 0.35
        let result = NSMutableAttributedString(string: text, attributes: [
            .font: UIFont.systemFont(ofSize: bodySize * scale),
            .foregroundColor: foregroundColor, .paragraphStyle: paragraph
        ])
        let firstParagraph = (text as NSString).paragraphRange(for: NSRange(location: 0, length: 0))
        if firstParagraph.length > 0 {
            result.addAttribute(.font, value: UIFont.systemFont(ofSize: bodySize * scale * 1.5, weight: .bold),
                                range: firstParagraph)
        }
        return result
    }
}

/// Native text selection, autocorrection, keyboard scrolling, and first-paragraph styling.
struct NoteTextEditor: UIViewRepresentable {
    @Binding var text: String
    let bodyFontSize: CGFloat
    @Binding var isEditing: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme
    private var ink: UIColor { colorScheme == .dark ? .white : .black }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.backgroundColor = .clear
        view.textColor = ink
        view.tintColor = ink
        view.alwaysBounceVertical = false
        view.textContainerInset = UIEdgeInsets(top: 12, left: 4, bottom: 24, right: 4)
        view.keyboardDismissMode = .interactive
        view.adjustsFontForContentSizeCategory = true
        view.delegate = context.coordinator
        view.accessibilityLabel = "Write a note"
        view.accessibilityIdentifier = "capture-note"
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        view.textColor = ink
        view.tintColor = ink
        view.keyboardAppearance = colorScheme == .dark ? .dark : .light
        let scaledSize = UIFontMetrics(forTextStyle: .body).scaledValue(for: bodyFontSize)
        let rendered = NoteTypography.text(text, bodySize: scaledSize, foregroundColor: ink)
        if view.attributedText != rendered {
            let selection = view.selectedRange
            view.attributedText = rendered
            let location = min(selection.location, (text as NSString).length)
            view.selectedRange = NSRange(location: location, length: min(selection.length, (text as NSString).length - location))
        }
        context.coordinator.updateTypingAttributes(view, size: scaledSize)
        if isEditing, !view.isFirstResponder { view.becomeFirstResponder() }
        else if !isEditing, view.isFirstResponder { view.resignFirstResponder() }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: NoteTextEditor
        init(parent: NoteTextEditor) { self.parent = parent }
        func textViewDidBeginEditing(_ textView: UITextView) { parent.isEditing = true }
        func textViewDidEndEditing(_ textView: UITextView) { parent.isEditing = false }
        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
            guard textView.markedTextRange == nil else { return }
            let selection = textView.selectedRange
            let size = UIFontMetrics(forTextStyle: .body).scaledValue(for: parent.bodyFontSize)
            textView.attributedText = NoteTypography.text(textView.text, bodySize: size, foregroundColor: parent.ink)
            textView.selectedRange = selection
            updateTypingAttributes(textView, size: size)
        }
        func textViewDidChangeSelection(_ textView: UITextView) {
            updateTypingAttributes(textView, size: UIFontMetrics(forTextStyle: .body).scaledValue(for: parent.bodyFontSize))
        }
        func updateTypingAttributes(_ textView: UITextView, size: CGFloat) {
            let prefix = (textView.text as NSString).substring(to: min(textView.selectedRange.location, (textView.text as NSString).length))
            let isTitle = !prefix.contains("\n")
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = size * 0.24
            paragraph.paragraphSpacing = size * 0.35
            textView.typingAttributes = [
                .font: UIFont.systemFont(ofSize: size * (isTitle ? 1.5 : 1), weight: isTitle ? .bold : .regular),
                .foregroundColor: parent.ink, .paragraphStyle: paragraph
            ]
        }
    }
}

/// Notes are real images, so every existing feed, gallery, and share surface can display them.
enum NoteCardRenderer {
    static func image(text: String, background: UIImage? = nil, fontSize: CGFloat = 20, appearance: ColorScheme = .dark) -> UIImage {
        let width: CGFloat = 1080
        let padding: CGFloat = 88
        let dark = appearance == .dark || background != nil
        let attributed = NoteTypography.text(text, bodySize: fontSize, scale: 3, foregroundColor: dark ? .white : .black)
        let textWidth = width - padding * 2
        let measured = attributed.boundingRect(with: CGSize(width: textWidth, height: .greatestFiniteMagnitude),
                                              options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        let size = CGSize(width: width, height: max(1440, ceil(measured.height) + padding * 2))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            (dark ? UIColor.black : UIColor.white).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            if let background {
                let scale = max(size.width / background.size.width, size.height / background.size.height)
                let scaled = CGSize(width: background.size.width * scale, height: background.size.height * scale)
                background.draw(in: CGRect(x: (size.width - scaled.width) / 2, y: (size.height - scaled.height) / 2,
                                           width: scaled.width, height: scaled.height))
                UIColor.black.withAlphaComponent(0.45).setFill()
                context.fill(CGRect(origin: .zero, size: size), blendMode: .normal)
            }
            attributed.draw(in: CGRect(x: padding, y: padding, width: textWidth, height: size.height - padding * 2))
        }
    }
}


struct NoteCardMetadata: Codable {
    var version = 1
    let text: String
    var fontSize: Double = 20
}

/// A draft is distinct from a posted note; accidental closing or mode switching never publishes it.
@MainActor
struct NoteDraftStore {
    private let defaults: UserDefaults
    private static let prefix = "journal.note-draft.v1."
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }
    func text(ownerID: String, date: Date) -> String { defaults.string(forKey: key(ownerID, date)) ?? "" }
    func save(_ text: String, ownerID: String, date: Date) {
        if text.isEmpty { defaults.removeObject(forKey: key(ownerID, date)) }
        else { defaults.set(text, forKey: key(ownerID, date)) }
    }
    func clear(ownerID: String, date: Date) { defaults.removeObject(forKey: key(ownerID, date)) }
    static func resetAll() {
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
    private func key(_ owner: String, _ date: Date) -> String {
        let parts = JournalCalendar.calendar.dateComponents([.year, .month, .day], from: date)
        return Self.prefix + owner + ".\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }
}
