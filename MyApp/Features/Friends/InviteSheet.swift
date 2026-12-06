import Contacts
import ContactsUI
import SwiftUI

struct InviteSheet: View {
    @Environment(AppStore.self) private var store
    @State private var search = ""
    @State private var copied = false
    @State private var selectingContacts = false
    @State private var contacts: [InviteContact] = []
    @State private var contactsError: String?

    private var link: URL { profileURL(for: store.me) }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Invite to Retro")
            ScrollView {
                VStack(spacing: 14) {
                    SearchField(text: $search)
                    HStack(alignment: .top, spacing: 0) {
                        Button { UIPasteboard.general.url = link; copied = true } label: {
                            shareOption(copied ? "Copied!" : "Copy Link", symbol: copied ? "checkmark" : "link", color: JournalStyle.field)
                        }.buttonStyle(.plain)
                        ShareLink(item: link, message: Text("Share a little of your everyday with me on Retro.")) {
                            shareOption("Message", symbol: "message.fill", color: .green, white: true)
                        }
                        Link(destination: whatsAppURL) {
                            shareOption("WhatsApp", symbol: "phone.bubble", color: Color(red: 0.10, green: 0.80, blue: 0.35), white: true)
                        }
                        ShareLink(item: link) {
                            shareOption("Share", symbol: "square.and.arrow.up", color: JournalStyle.field)
                        }
                    }.padding(.vertical, 16).padding(.horizontal, 12)
                        .background(JournalStyle.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 28))
                    ForEach(store.friends.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }) { person in
                        HStack(spacing: 16) {
                            AvatarView(person: person)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(person.name).fontWeight(.semibold)
                                Text("@\(person.username)").foregroundStyle(.secondary)
                            }.font(.system(size: 15))
                            Spacer()
                            Label("Joined", systemImage: "checkmark").font(.system(size: 14, weight: .semibold))
                                .padding(.horizontal, 14).padding(.vertical, 10)
                                .foregroundStyle(JournalStyle.background).background(.primary, in: Capsule())
                        }.padding(.vertical, 12)
                    }
                    Divider().padding(.horizontal, -16)
                    if contacts.isEmpty {
                        VStack(spacing: 16) {
                            Image(systemName: "person.crop.rectangle").font(.system(size: 28)).padding(.top, 20)
                            Text("Find your people").font(.system(size: 20, weight: .semibold))
                            Text("Choose contacts to invite. A message is only sent when you share it yourself.")
                                .font(.system(size: 15)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                                .lineSpacing(4)
                            Button("Connect Contacts") { Task { await connectContacts() } }
                                .buttonStyle(OutlineButtonStyle()).padding(.top, 8)
                            Button("Select Contacts") { selectingContacts = true }.buttonStyle(OutlineButtonStyle())
                        }.padding(.horizontal, 36).padding(.top, 6)
                    } else {
                        ForEach(filteredContacts) { contact in
                            HStack {
                                Text(contact.name).fontWeight(.medium)
                                Spacer()
                                ShareLink(item: link, message: Text("Join me on Retro, \(contact.name)!")) {
                                    Text("Invite").font(.system(size: 14, weight: .semibold))
                                        .padding(.horizontal, 16).padding(.vertical, 8).background(JournalStyle.field, in: Capsule())
                                }
                            }.padding(.vertical, 8)
                        }
                        Button("Select More Contacts") { selectingContacts = true }.buttonStyle(OutlineButtonStyle())
                    }
                    if let contactsError { Text(contactsError).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                }.padding(16)
            }.scrollDismissesKeyboard(.interactively)
        }.sheet(isPresented: $selectingContacts) {
            NativeContactPicker(selection: { chosen in
                contacts = chosen; selectingContacts = false
            }, cancellation: { selectingContacts = false })
        }
        .sensoryFeedback(.success, trigger: copied) { _, _ in store.state.hapticsEnabled }
        .task(id: copied) {
            if copied { try? await Task.sleep(for: .seconds(2)); copied = false }
        }
    }

    private var filteredContacts: [InviteContact] {
        contacts.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
    }
    private var whatsAppURL: URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "wa.me"
        components.path = "/"
        components.queryItems = [URLQueryItem(name: "text", value: "Join me on Retro: \(link.absoluteString)")]
        return components.url ?? link
    }
    private func shareOption(_ title: String, symbol: String, color: Color, white: Bool = false) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 25, weight: .medium))
                .foregroundStyle(white ? .white : Color.primary).frame(width: 60, height: 60).background(color, in: Circle())
            Text(title).font(.system(size: 13, weight: .medium))
        }.frame(maxWidth: .infinity)
    }

    private func connectContacts() async {
        do {
            let contactStore = CNContactStore()
            guard try await contactStore.requestAccess(for: .contacts) else {
                contactsError = "Contacts access is off. You can still select individual contacts or share your profile."
                return
            }
            // CNContactStore enumeration is synchronous; keep address book I/O off the UI thread.
            let loaded = try await Task.detached {
                let reader = CNContactStore()
                let keys = [CNContactGivenNameKey, CNContactFamilyNameKey] as [CNKeyDescriptor]
                let request = CNContactFetchRequest(keysToFetch: keys)
                request.sortOrder = .userDefault
                var result: [InviteContact] = []
                try reader.enumerateContacts(with: request) { contact, _ in
                    let name = "\(contact.givenName) \(contact.familyName)".trimmingCharacters(in: .whitespaces)
                    if !name.isEmpty { result.append(InviteContact(id: contact.identifier, name: name)) }
                }
                return result
            }.value
            contacts = loaded
            contactsError = loaded.isEmpty ? "No contacts are available. Try Select Contacts." : nil
        } catch { contactsError = error.localizedDescription }
    }
}

struct InviteContact: Identifiable, Sendable {
    let id: String
    let name: String
}

private struct NativeContactPicker: UIViewControllerRepresentable {
    var selection: ([InviteContact]) -> Void
    var cancellation: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(selection: selection, cancellation: cancellation) }
    func makeUIViewController(context: Context) -> CNContactPickerViewController {
        let picker = CNContactPickerViewController()
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: CNContactPickerViewController, context: Context) {}
    final class Coordinator: NSObject, CNContactPickerDelegate {
        var selection: ([InviteContact]) -> Void
        var cancellation: () -> Void
        init(selection: @escaping ([InviteContact]) -> Void, cancellation: @escaping () -> Void) {
            self.selection = selection
            self.cancellation = cancellation
        }
        func contactPickerDidCancel(_ picker: CNContactPickerViewController) { cancellation() }
        func contactPicker(_ picker: CNContactPickerViewController, didSelect contacts: [CNContact]) {
            selection(contacts.map {
                InviteContact(id: $0.identifier, name: "\($0.givenName) \($0.familyName)".trimmingCharacters(in: .whitespaces))
            })
        }
    }
}

