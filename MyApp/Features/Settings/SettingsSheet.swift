import SwiftUI

struct SettingsSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appearance") private var appearance = Appearance.system.rawValue
    @State private var editingProfile = false
    @State private var inviting = false
    @State private var premium = false
    @State private var recaps = false

    @State private var privacy = false
    @State private var developerAccounts = false

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    profileCard
                    OracleVoicePreferencesView(personID: store.me.id)
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Make yourself at home").font(.headline)
                        Picker("Appearance", selection: $appearance) {
                            ForEach(Appearance.allCases) { option in Text(option.title).tag(option.rawValue) }
                        }.pickerStyle(.segmented).accessibilityIdentifier("appearance-picker")
                        Toggle("Haptics", isOn: $store.state.hapticsEnabled)
                    }.padding(20).background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 22))
                    Button { privacy = true } label: {
                        Label("Privacy & this demo", systemImage: "hand.raised").frame(maxWidth: .infinity, alignment: .leading).padding(20)
                    }.buttonStyle(.plain).background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 22))
                    Button { developerAccounts = true } label: {
                        Label("Dev", systemImage: "hammer").frame(maxWidth: .infinity, alignment: .leading).padding(20)
                    }.buttonStyle(.plain).background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 22))
                        .accessibilityIdentifier("settings.dev")
                    Text("Tribe · A little of your everyday.").font(.footnote).foregroundStyle(.secondary)
                    Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"))")
                        .font(.caption).foregroundStyle(.tertiary)
                }.padding(20)
            }.navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { dismiss() } label: { Image(systemName: "xmark") }
                            .accessibilityLabel("Close").accessibilityIdentifier("settings.close")
                    }
                }
        }
        .sheet(isPresented: $editingProfile) { EditProfileSheet(person: store.me).journalSheet() }
        .sheet(isPresented: $privacy) { TribePrivacySheet().journalSheet() }
        .sheet(isPresented: $developerAccounts) { DeveloperAccountsSheet { dismiss() }.journalSheet() }
        .sensoryFeedback(.selection, trigger: appearance) { _, _ in store.state.hapticsEnabled }
    }

    private var profileCard: some View {
        Button { editingProfile = true } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(store.me.name).font(.system(size: 18, weight: .semibold))
                    Text("@\(store.me.username)").font(.system(size: 17)).foregroundStyle(.secondary)
                    Label(store.me.homebase, systemImage: "location.fill").font(.system(size: 14))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(.primary.opacity(0.04), in: Capsule()).padding(.top, 10)
                }
                Spacer(minLength: 0)
                AvatarView(person: store.me, size: 80)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "pencil").font(.system(size: 16)).frame(width: 30, height: 30)
                            .background(JournalStyle.background, in: Circle()).shadow(color: .black.opacity(0.10), radius: 6, y: 3)
                    }
            }.padding(24).background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 30))
        }.buttonStyle(.plain).accessibilityLabel("Edit profile")
    }
    private func sectionLabel(_ title: String) -> some View {
        Text(title).font(.system(size: 15)).foregroundStyle(.secondary).padding(.leading, 20)
    }
    private func settingsRow(_ title: String, detail: String? = nil) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).fontWeight(.semibold)
                if let detail { Text(detail).foregroundStyle(.secondary) }
            }.font(.system(size: 15))
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 18, weight: .medium)).foregroundStyle(.secondary)
        }.padding(20).frame(minHeight: 64).contentShape(Rectangle())
    }
}

private struct EditProfileSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var username: String
    @State private var homebase: String
    @State private var age: String
    @State private var instagram: String
    @State private var snapchat: String
    @State private var phoneNumber: String

    init(person: Person) {
        _name = State(initialValue: person.name)
        _username = State(initialValue: person.username)
        _homebase = State(initialValue: person.homebase)
        _age = State(initialValue: person.age.map(String.init) ?? "")
        _instagram = State(initialValue: OraclePublicProfileData.contacts(for: person).instagram)
        _snapchat = State(initialValue: OraclePublicProfileData.contacts(for: person).snapchat)
        _phoneNumber = State(initialValue: OraclePublicProfileData.contacts(for: person).phone)
    }
    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Edit Profile")
            Form {
                Section {
                    HStack {
                        ProfilePhotoAvatar(person: store.me, size: 64, canEdit: true, identifier: "settings.profile.avatar")
                        Spacer()
                        Text("Profile photo").foregroundStyle(.secondary)
                    }.padding(.vertical, 4)
                }
                Section {
                    TextField("Name", text: $name).textContentType(.name)
                    TextField("Username", text: $username).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Location", text: $homebase)
                    TextField("Age", text: $age).keyboardType(.numberPad)
                        .accessibilityIdentifier("profile-age")
                }
                Section("Contacts") {
                    TextField("Instagram", text: $instagram).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("profile.edit.instagram")
                    TextField("Snapchat", text: $snapchat).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("profile.edit.snapchat")
                    TextField("Phone number", text: $phoneNumber).textContentType(.telephoneNumber).keyboardType(.phonePad)
                        .accessibilityIdentifier("profile.edit.phone")
                }
                Section {
                    Button("Save Changes") {
                        store.updateProfile(name: name, username: username, homebase: homebase)
                        store.updateProfileAge(Int(age))
                        if store.updateProfileContacts(instagram: instagram, snapchat: snapchat, phoneNumber: phoneNumber) { dismiss() }
                    }.disabled((!age.isEmpty && !(Int(age).map { (1...120).contains($0) } ?? false)) || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }.scrollContentBackground(.hidden)
        }
    }
}

private struct DeveloperAccountsSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var selected: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(store.people) { person in
                        Button {
                            if store.switchAccount(to: person.id) { dismiss(); selected() }
                        } label: {
                            HStack(spacing: 14) {
                                AvatarView(person: person, size: 48)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(person.name).font(.system(size: 16, weight: .semibold))
                                    Text("@\(person.username)").font(.system(size: 14)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if person.id == store.me.id { Image(systemName: "checkmark") }
                            }.padding(16).background(JournalStyle.surface, in: RoundedRectangle(cornerRadius: 22))
                        }.buttonStyle(.plain).accessibilityIdentifier("dev.account.\(person.id)")
                    }
                }.padding(20)
            }.navigationTitle("Dev").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
    }
}

private struct NotificationPreferencesView: View {
    let email: Bool
    @Environment(AppStore.self) private var store
    var body: some View {
        @Bindable var store = store
        Form {
            Section {
                if email { Toggle("Email updates", isOn: $store.state.emailEnabled) }
                else { Toggle("Activity notifications", isOn: $store.state.notificationsEnabled) }
            } footer: {
                Text("Your preference is saved. Delivery will be available when accounts are connected.")
            }
        }.navigationTitle(email ? "Email Settings" : "Notifications")
            .navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
    }
}

private struct RedeemCodeView: View {
    @State private var code = ""
    @State private var checked = false
    var body: some View {
        Form {
            Section {
                TextField("Enter your code", text: $code).textInputAutocapitalization(.characters).autocorrectionDisabled()
                Button("Redeem") { checked = true }.disabled(code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } footer: { Text("Code redemption will be available when Retro launches.") }
        }.navigationTitle("Redeem a Code").navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .alert("Coming soon", isPresented: $checked) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Keep your code. You'll be able to redeem it when accounts are available.")
            }
    }
}

private struct PremiumSheet: View {
    var body: some View {
        VStack(spacing: 24) {
            SheetHeader(title: "Retro Premium")
            Spacer()
            Image(systemName: "sparkles").font(.system(size: 60, weight: .ultraLight))
            Text("More of the good stuff.").font(JournalStyle.heading(34)).multilineTextAlignment(.center)
            Text("More ways to collect, revisit, and share your favorite memories.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            Text("Subscriptions will be available when Retro launches.").font(.footnote)
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            Spacer()
        }.padding(.horizontal, 24)
    }
}

