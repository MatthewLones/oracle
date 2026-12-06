import Foundation
import PDFKit
import ZIPFoundation

/// Reads selected text entries in place. Archive paths are never extracted to disk.
struct IntegrationFileParser {
    private(set) var items: [IntegrationItem] = []
    private(set) var limited = false
    let provider: IntegrationProvider
    static let extensions: Set<String> = ["json", "txt", "md", "markdown", "html", "htm", "csv", "ics", "enex", "pdf", "js"]
    static func prepare(_ urls: [URL], provider: IntegrationProvider, staging: URL) throws -> IntegrationPreparedImport {
        var parser = Self(provider: provider), originals = 0, bytes = 0
        let raw = staging.appending(path: "raw")
        try FileManager.default.createDirectory(at: raw, withIntermediateDirectories: true)
        for selected in urls {
            let granted = selected.startAccessingSecurityScopedResource()
            defer { if granted { selected.stopAccessingSecurityScopedResource() } }
            let values = try selected.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isSymbolicLink != true else { continue }
            let files: [URL]
            if values.isDirectory == true {
                let enumerator = FileManager.default.enumerator(at: selected, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles, .skipsPackageDescendants])
                var selectedFiles: [URL] = []
                while let file = enumerator?.nextObject() as? URL {
                    let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                    if info.isSymbolicLink == true { enumerator?.skipDescendants(); continue }
                    if info.isRegularFile == true && Self.extensions.contains(file.pathExtension.lowercased()) { selectedFiles.append(file) }
                    guard selectedFiles.count <= 1000 else { throw IntegrationImportError.message("Choose a smaller folder, with up to 1,000 text files.") }
                }
                files = selectedFiles.sorted { $0.path < $1.path }
            } else { files = [selected] }
            for file in files {
                let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                bytes += size
                guard bytes <= 100_000_000 else { throw IntegrationImportError.message("Choose an export smaller than 100 MB, or select its conversation and text files.") }
                let saved = raw.appending(path: "\(originals)-\(UUID().uuidString).source")
                var coordinationError: NSError?, copyError: Error?
                NSFileCoordinator().coordinate(readingItemAt: file, options: .withoutChanges, error: &coordinationError) { coordinated in
                    do { try FileManager.default.copyItem(at: coordinated, to: saved) } catch { copyError = error }
                }
                if let coordinationError { throw coordinationError }
                if let copyError { throw copyError }
                try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: saved.path)
                let ext = file.pathExtension.lowercased()
                if ext == "zip" {
                    let archive = try Archive(url: saved, accessMode: .read)
                    var expanded = 0, count = 0
                    for entry in archive {
                        guard !entry.path.hasPrefix("/"), !entry.path.contains("\\"), !entry.path.split(separator: "/").contains("..") else {
                            throw IntegrationImportError.message("This archive contains an unsafe file path. Choose a different export.")
                        }
                        guard entry.type == .file, !entry.path.hasPrefix("__MACOSX/"), Self.extensions.contains(URL(fileURLWithPath: entry.path).pathExtension.lowercased()) else { continue }
                        count += 1
                        guard count <= 1000, entry.uncompressedSize <= 40_000_000 else { throw IntegrationImportError.message("This export is too large to read on this iPhone. Choose a smaller text export.") }
                        var data = Data()
                        let checksum = try archive.extract(entry) { chunk in
                            expanded += chunk.count
                            guard expanded <= 100_000_000, data.count + chunk.count <= 40_000_000 else { throw IntegrationImportError.message("Choose a smaller archive.") }
                            data.append(chunk)
                        }
                        guard checksum == entry.checksum else { throw IntegrationImportError.message("This archive is damaged. Choose a fresh export.") }
                        try parser.read(data, filename: entry.path)
                    }
                } else {
                    guard Self.extensions.contains(ext), size <= 40_000_000 else { throw IntegrationImportError.message("Choose text, JSON, Markdown, HTML, PDF, CSV, ICS, ENEX or ZIP files.") }
                    try parser.read(Data(contentsOf: saved), filename: file.lastPathComponent)
                }
                originals += 1
            }
        }
        guard !parser.items.isEmpty else { throw IntegrationImportError.message("No text was found. Choose an export containing conversations, posts or notes.") }
        let origins = urls.map(\.lastPathComponent).joined(separator: "\n")
        try IntegrationLibrary.protectedWrite(Data(origins.utf8), to: staging.appending(path: "origins.txt"))
        return IntegrationPreparedImport(items: parser.items, fileCount: originals, limited: parser.limited)
    }
    mutating func add(_ text: String, title: String, source: String, externalID: String? = nil, date: Date? = nil) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        guard items.count < 3000 else { limited = true; return }
        if clean.count > 12_000 { limited = true }
        let identity = externalID ?? source + ":" + (date.map { String($0.timeIntervalSince1970) } ?? "") + ":" + clean
        items.append(IntegrationItem(id: IntegrationLibrary.digest(provider.rawValue + ":" + identity), title: String(title.prefix(120)), text: String(clean.prefix(12_000)), source: source, date: date))
    }
    mutating func read(_ data: Data, filename: String) throws {
        let ext = URL(fileURLWithPath: filename).pathExtension.lowercased()
        if (provider == .chatgpt || provider == .claude) && ext != "json" { return }
        let title = URL(fileURLWithPath: filename).deletingPathExtension().lastPathComponent.replacingOccurrences(of: "_", with: " ")
        if ext == "pdf" {
            guard let document = PDFDocument(data: data) else { throw IntegrationImportError.message("This PDF could not be read.") }
            for page in 0..<document.pageCount {
                add(document.page(at: page)?.string ?? "", title: "\(title) · \(page + 1)", source: filename)
            }
            return
        }
        guard var text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) else { return }
        if ext == "json" || ext == "js" {
            if ext == "js", let start = text.firstIndex(where: { $0 == "[" || $0 == "{" }) {
                text = String(text[start...]).trimmingCharacters(in: CharacterSet(charactersIn: "; \n\r"))
            }
            guard let json = try? JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed]) else {
                throw IntegrationImportError.message("A JSON file in this export could not be read. Choose a fresh export.")
            }
            if provider == .chatgpt || provider == .claude { conversations(json, source: filename) }
            else { genericJSON(json, path: title, source: filename, depth: 0) }
        } else if ext == "enex" {
            let notes = IntegrationENEXReader(); let parser = XMLParser(data: data); parser.delegate = notes
            guard parser.parse() else { throw IntegrationImportError.message("This Evernote export could not be read.") }
            for note in notes.notes { add(Self.plainHTML(note.1), title: note.0, source: filename) }
        } else if ext == "ics" {
            let lines = text.replacingOccurrences(of: "\r\n ", with: "").components(separatedBy: .newlines)
            var fields: [String: String] = [:]
            for line in lines {
                if line.hasPrefix("BEGIN:VEVENT") || line.hasPrefix("BEGIN:VTODO") { fields = [:] }
                else if line.hasPrefix("END:VEVENT") || line.hasPrefix("END:VTODO") {
                    let value = [fields["SUMMARY"], fields["DTSTART"], fields["LOCATION"], fields["DESCRIPTION"]].compactMap { $0 }.joined(separator: "\n")
                    add(value, title: fields["SUMMARY"] ?? title, source: filename, externalID: fields["UID"])
                } else if let colon = line.firstIndex(of: ":") {
                    let key = line[..<colon].split(separator: ";").first.map(String.init) ?? ""
                    fields[key] = String(line[line.index(after: colon)...]).replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\\,", with: ",")
                }
            }
        } else {
            if ext == "html" || ext == "htm" { text = Self.plainHTML(text) }
            var remaining = text[...], part = 1
            while !remaining.isEmpty {
                let end = remaining.index(remaining.startIndex, offsetBy: min(10_000, remaining.count))
                add(String(remaining[..<end]), title: part == 1 ? title : "\(title) · \(part)", source: filename)
                remaining = remaining[end...]; part += 1
                if items.count >= 3000 { limited = limited || !remaining.isEmpty; break }
            }
        }
    }
    private mutating func conversations(_ json: Any, source: String) {
        let object = json as? [String: Any]
        let conversations = (json as? [[String: Any]]) ?? (object?["conversations"] as? [[String: Any]]) ?? object.map { [$0] } ?? []
        for conversation in conversations {
            let title = conversation["title"] as? String ?? conversation["name"] as? String ?? "Conversation"
            let conversationID = conversation["uuid"] as? String ?? conversation["id"] as? String ?? title
            if provider == .chatgpt, let mapping = conversation["mapping"] as? [String: [String: Any]] {
                for key in mapping.keys.sorted() {
                    guard let message = mapping[key]?["message"] as? [String: Any],
                          (message["author"] as? [String: Any])?["role"] as? String == "user" else { continue }
                    let content = message["content"] as? [String: Any] ?? [:]
                    let text = (content["parts"] as? [Any])?.compactMap { $0 as? String }.joined(separator: "\n") ?? content["text"] as? String ?? ""
                    add(text, title: title, source: source, externalID: conversationID + ":" + key, date: Self.date(message["create_time"]))
                }
            } else if provider == .claude, let messages = conversation["chat_messages"] as? [[String: Any]] {
                for message in messages where ["human", "user"].contains(message["sender"] as? String ?? "") {
                    let text = message["text"] as? String ?? (message["content"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined(separator: "\n") ?? ""
                    add(text, title: title, source: source, externalID: (message["uuid"] as? String).map { conversationID + ":" + $0 }, date: Self.date(message["created_at"]))
                }
            }
        }
    }
    private mutating func genericJSON(_ value: Any, path: String, source: String, depth: Int) {
        guard depth < 16, items.count < 3000 else { limited = true; return }
        if let array = value as? [Any] {
            for element in array.prefix(10_000) { genericJSON(element, path: path, source: source, depth: depth + 1) }
        } else if let object = value as? [String: Any] {
            let name = object["title"] as? String ?? object["name"] as? String ?? path
            let sender = object["sender_name"] as? String
            let keys = ["text", "content", "description", "caption", "biography", "bio", "value", "note", "full_text", "post", "comment", "message"]
            var values = keys.compactMap { key -> String? in
                guard let value = object[key] as? String, !value.hasPrefix("http"), !value.isEmpty else { return nil }
                return value
            }
            if values.isEmpty, let caption = object["title"] as? String, !caption.isEmpty { values.append(caption) }
            if !values.isEmpty {
                let body = values.joined(separator: "\n")
                add(sender.map { "\($0): \(body)" } ?? body, title: sender.map { "Conversation · \($0)" } ?? name, source: source, date: Self.date(object["timestamp_ms"], milliseconds: true) ?? Self.date(object["timestamp"]))
            }
            for key in object.keys.sorted() where object[key] is [String: Any] || object[key] is [Any] {
                genericJSON(object[key]!, path: key.replacingOccurrences(of: "_", with: " "), source: source, depth: depth + 1)
            }
        } else if let string = value as? String, !string.hasPrefix("http") { add(string, title: path, source: source) }
    }
    static func date(_ value: Any?, milliseconds: Bool = false) -> Date? {
        if let number = value as? NSNumber { return Date(timeIntervalSince1970: number.doubleValue / (milliseconds ? 1000 : 1)) }
        if let text = value as? String {
            let formatter = ISO8601DateFormatter()
            if let date = formatter.date(from: text) { return date }
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter.date(from: text)
        }
        return nil
    }
    static func plainHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "<(script|style)[^>]*>[\\s\\S]*?</\\1>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "</(p|div|li|h[1-6])>|<br[^>]*>", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&#39;", with: "'")
    }
}

private final class IntegrationENEXReader: NSObject, XMLParserDelegate {
    var notes: [(String, String)] = []
    private var key = "", title = "", content = ""
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        key = name
        if name == "note" { title = ""; content = "" }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { if key == "title" { title += string }; if key == "content" { content += string } }
    func parser(_ parser: XMLParser, foundCDATA data: Data) { if key == "content" { content += String(decoding: data, as: UTF8.self) } }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if name == "note" { notes.append((title.isEmpty ? "Note" : title, content)) }; key = ""
    }
}
