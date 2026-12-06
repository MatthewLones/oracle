import Foundation

// Stable IDs also namespace local archives and future backend connectors.
enum IntegrationProvider: String, Codable, CaseIterable, Identifiable, Sendable {
    case chatgpt, claude, metaAI, gemini, grok
    case instagram, linkedIn, x, facebook
    case notion, obsidian, googleDocs, appleNotes, evernote, files
    case googleCalendar, appleCalendar, outlookCalendar, reminders, todoist
    var id: String { rawValue }
    enum Group: String, CaseIterable { case ai = "AI context", social = "Social", knowledge = "Personal knowledge", routine = "Life & routines" }
    var group: Group {
        switch self {
        case .chatgpt, .claude, .metaAI, .gemini, .grok: .ai
        case .instagram, .linkedIn, .x, .facebook: .social
        case .notion, .obsidian, .googleDocs, .appleNotes, .evernote, .files: .knowledge
        default: .routine
        }
    }
    var name: String {
        switch self {
        case .chatgpt: "ChatGPT"; case .claude: "Claude"; case .metaAI: "Meta AI"; case .gemini: "Gemini"; case .grok: "Grok"
        case .instagram: "Instagram"; case .linkedIn: "LinkedIn"; case .x: "X"; case .facebook: "Facebook"
        case .notion: "Notion"; case .obsidian: "Obsidian"; case .googleDocs: "Google Docs"; case .appleNotes: "Apple Notes"; case .evernote: "Evernote"
        case .files: "Journals & files"; case .googleCalendar: "Google Calendar"; case .appleCalendar: "Apple Calendar"
        case .outlookCalendar: "Outlook Calendar"; case .reminders: "Apple Reminders"; case .todoist: "Todoist"
        }
    }
    var asset: String? {
        switch self {
        case .grok: "IntegrationGrok"
        case .linkedIn: "IntegrationLinkedIn"
        case .chatgpt: "IntegrationChatGPT"; case .claude: "IntegrationClaude"; case .metaAI: "IntegrationMetaAI"; case .gemini: "IntegrationGemini"
        case .instagram: "InstagramGlyph"; case .x: "IntegrationX"; case .facebook: "IntegrationFacebook"; case .notion: "IntegrationNotion"
        case .obsidian: "IntegrationObsidian"; case .googleDocs: "IntegrationGoogleDocs"; case .evernote: "IntegrationEvernote"
        case .googleCalendar: "IntegrationGoogleCalendar"; case .todoist: "IntegrationTodoist"
        default: nil
        }
    }
    var symbol: String {
        switch self {
        case .appleCalendar, .outlookCalendar: "calendar"; case .reminders: "list.bullet.circle"; case .appleNotes: "note.text"
        case .files: "folder"; case .linkedIn: "person.crop.square"; case .grok: "sparkle"; default: "link"
        }
    }
    var native: Bool { self == .appleCalendar || self == .reminders }
    var hint: String {
        switch self {
        case .chatgpt: "Export your data in ChatGPT → Settings → Data controls. Choose the ZIP or conversation JSON here."
        case .claude: "Export your data from Claude on the web → Settings → Privacy. Choose the ZIP or conversation JSON here."
        case .instagram, .facebook, .metaAI: "In Accounts Center, export your information to your device in JSON format. Choose the ZIP or exported folder here."
        case .notion: "Export your pages as Markdown or HTML, then choose the ZIP or folder."
        case .obsidian: "Choose your vault folder or the Markdown notes you want to import."
        case .googleDocs: "Download your documents as text or PDF. You can also choose a Takeout archive."
        case .appleNotes: "Export your notes as PDF or text, then choose the files here."
        case .evernote: "Export your notes as ENEX or HTML, then choose the export."
        case .googleCalendar, .outlookCalendar: "Export your calendar as an ICS file, or choose an export archive."
        case .appleCalendar: "Choose calendars from your iPhone. Imports include the past year and the next 90 days."
        case .reminders: "Choose reminder lists from your iPhone to import."
        case .todoist: "Export a project as CSV, then choose the file or archive."
        case .gemini: "Choose your Gemini export from Google Takeout, or saved conversation files."
        case .grok: "Choose your conversation data export or saved conversation files."
        case .linkedIn: "Download your LinkedIn data archive, then choose the ZIP or CSV files."
        case .x: "Choose your X data archive, or exported JSON and text files."
        case .files: "Choose journals, notes or documents as text, Markdown, JSON, HTML, PDF, CSV or ENEX. Folders and ZIPs work too."
        }
    }
    var exportURL: URL? {
        let value: String?
        switch self {
        case .chatgpt: value = "https://help.openai.com/en/articles/7260999-exporting-your-chatgpt-history-and-data"
        case .claude: value = "https://support.claude.com/en/articles/9450526-export-your-claude-data"
        case .instagram, .metaAI, .facebook: value = "https://accountscenter.instagram.com/info_and_permissions/"
        case .gemini, .googleDocs, .googleCalendar: value = "https://takeout.google.com/"
        case .grok: value = "https://grok.com/"
        case .linkedIn: value = "https://www.linkedin.com/psettings/member-data"
        case .x: value = "https://x.com/settings/download_your_data"
        case .notion: value = "https://www.notion.com/help/export-your-content"
        case .obsidian: value = "https://obsidian.md/help/data-storage"
        case .appleNotes: value = "https://support.apple.com/guide/iphone/iphdf551cfa2/ios"
        case .evernote: value = "https://help.evernote.com/hc/en-us/articles/209005557"
        case .outlookCalendar: value = "https://outlook.live.com/calendar/0/options/calendar/SharedCalendars"
        case .todoist: value = "https://www.todoist.com/help/account-and-billing/security/import-or-export-a-project-as-a-csv-file-in-todoist-YC8YvN"
        case .files: value = "https://support.apple.com/102570"
        case .appleCalendar, .reminders: value = nil
        }
        return value.flatMap(URL.init(string:))
    }
}

struct IntegrationItem: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let text: String
    let source: String
    var date: Date? = nil
}

struct IntegrationConnection: Codable, Identifiable, Sendable {
    let provider: IntegrationProvider
    let version: String
    let importedAt: Date
    let itemCount: Int
    let fileCount: Int
    let demo: Bool
    var enabled: Bool
    let limited: Bool
    let samples: [IntegrationItem]
    var id: String { provider.rawValue }
}

struct IntegrationPreparedImport: Sendable {
    let items: [IntegrationItem]
    let fileCount: Int
    let limited: Bool
}

enum IntegrationImportError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let text) = self { text } else { nil } }
}
