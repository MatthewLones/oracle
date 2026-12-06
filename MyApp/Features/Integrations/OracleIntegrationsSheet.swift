import SwiftUI
import UniformTypeIdentifiers

struct OracleIntegrationsSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    private var sources: [IntegrationConnection] { store.integrations.connections(ownerID: store.me.id) }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Integrations").font(JournalStyle.heading(41)).tracking(-1)
                        Spacer()
                        Text("\(sources.count)").font(.system(size: 15)).foregroundStyle(.secondary).monospacedDigit()
                    }
                    if !sources.isEmpty {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                            ForEach(sources) { source in
                                NavigationLink { IntegrationDetailView(provider: source.provider) } label: {
                                    VStack(alignment: .leading, spacing: 16) {
                                        HStack { IntegrationLogo(provider: source.provider, size: 35); Spacer(); Image(systemName: source.demo ? "eye" : "checkmark.circle.fill").foregroundStyle(source.demo ? Color.secondary : DiscoveryStyle.forest) }
                                        VStack(alignment: .leading, spacing: 5) {
                                            Text(source.provider.name).font(.system(size: 15, weight: .medium))
                                            Text(source.demo ? "Demo · \(source.itemCount) items" : "\(source.itemCount.formatted()) items").font(.system(size: 12)).foregroundStyle(.secondary)
                                        }
                                    }.padding(17).frame(maxWidth: .infinity, alignment: .leading)
                                        .background(.white, in: RoundedRectangle(cornerRadius: 24))
                                        .overlay(RoundedRectangle(cornerRadius: 24).stroke(JournalStyle.line, lineWidth: 0.7))
                                        .shadow(color: .black.opacity(0.035), radius: 10, y: 4)
                                }.buttonStyle(.plain).accessibilityIdentifier("integration.connected.\(source.provider.id)")
                            }
                        }
                    }
                    ForEach(IntegrationProvider.Group.allCases, id: \.rawValue) { group in
                        VStack(alignment: .leading, spacing: 12) {
                            Text(group.rawValue).font(JournalStyle.heading(26)).tracking(-0.5)
                            VStack(spacing: 0) {
                                ForEach(IntegrationProvider.allCases.filter { $0.group == group }) { provider in
                                    NavigationLink { IntegrationDetailView(provider: provider) } label: {
                                        HStack(spacing: 14) {
                                            IntegrationLogo(provider: provider)
                                            Text(provider.name).font(.system(size: 16, weight: .medium))
                                            Spacer(minLength: 6)
                                            if let connection = store.integrations.connection(provider, ownerID: store.me.id) {
                                                Text(connection.demo ? "Demo" : "Imported").font(.system(size: 11, weight: .medium)).foregroundStyle(DiscoveryStyle.forest)
                                            }
                                            Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(.secondary)
                                        }.padding(.horizontal, 15).padding(.vertical, 14).contentShape(Rectangle())
                                    }.buttonStyle(.plain).accessibilityIdentifier("integration.option.\(provider.id)")
                                    if provider != IntegrationProvider.allCases.last(where: { $0.group == group }) { Divider().padding(.leading, 71) }
                                }
                            }.background(JournalStyle.surface.opacity(0.45), in: RoundedRectangle(cornerRadius: 23))
                        }
                    }
                    Label("Stored on this iPhone", systemImage: "lock").font(.system(size: 12)).foregroundStyle(.secondary).padding(.bottom, 12)
                }.padding(.horizontal, 22).padding(.top, 18).padding(.bottom, 28)
            }.background(JournalStyle.background).scrollIndicators(.hidden)
                .navigationTitle("").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close integrations") } }
        }.accessibilityIdentifier("integrations.hub")
    }
}

struct IntegrationDetailView: View {
    let provider: IntegrationProvider
    @Environment(AppStore.self) private var store
    @State private var picker = false
    @State private var nativePicker = false
    @State private var busy = false
    @State private var error: String?
    @State private var removal = false
    @State private var records: [IntegrationItem] = []
    @State private var access = NativeIntegrationAccess()
    private var ownerID: String { store.me.id }
    private var connection: IntegrationConnection? { store.integrations.connection(provider, ownerID: ownerID) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 27) {
                VStack(alignment: .leading, spacing: 20) {
                    IntegrationLogo(provider: provider, size: 66)
                    Text(provider.name).font(JournalStyle.heading(42)).tracking(-1)
                    if let connection {
                        HStack(spacing: 8) {
                            Image(systemName: connection.demo ? "eye" : "checkmark.circle.fill")
                            Text(connection.demo ? "Demo preview" : "Imported").font(.system(size: 13, weight: .medium))
                            Text("· \(connection.itemCount.formatted()) items").font(.system(size: 13))
                        }.foregroundStyle(DiscoveryStyle.forest).accessibilityIdentifier("integration.status")
                        if !connection.demo {
                            Text(connection.importedAt.formatted(.dateTime.month(.abbreviated).day().hour().minute())).font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                    }
                }
                Text(provider.hint).font(.system(size: 15)).lineSpacing(5).foregroundStyle(.secondary)
                VStack(spacing: 14) {
                    Button {
                        if provider.native {
                            perform { try await access.request(provider); nativePicker = true }
                        } else { picker = true }
                    } label: {
                        HStack(spacing: 10) {
                            if busy { ProgressView() }
                            Text(busy ? "Importing…" : provider.native ? "Choose \(provider == .reminders ? "lists" : "calendars")" : "Import export")
                            if !busy { Image(systemName: provider.native ? "plus" : "arrow.down.doc") }
                        }.frame(maxWidth: .infinity)
                    }.buttonStyle(DiscoveryNeutralButton()).disabled(busy).accessibilityIdentifier("integration.import")
                    if let url = provider.exportURL { Link("Open export settings", destination: url).font(.system(size: 13, weight: .medium)) }
                    if connection == nil || connection?.demo == true {
                        Button("Preview with demo data") {
                            let owner = ownerID
                            perform { try await store.integrations.importItems(IntegrationLibrary.demoItems(provider), provider: provider, ownerID: owner, demo: true) }
                        }.font(.system(size: 13)).buttonStyle(.plain).foregroundStyle(.secondary).disabled(busy).accessibilityIdentifier("integration.demo")
                    }
                }
                if let error { Text(error).font(.system(size: 13)).foregroundStyle(.red).accessibilityIdentifier("integration.error") }
                if let connection {
                    if !connection.demo {
                        Toggle(isOn: Binding(get: { self.connection?.enabled ?? false }, set: { value in
                            do { try store.integrations.setEnabled(value, provider: provider, ownerID: ownerID) } catch { self.error = error.localizedDescription }
                        })) { Text("Use in Oracle").font(.system(size: 15, weight: .medium)) }.tint(DiscoveryStyle.forest).disabled(busy).accessibilityIdentifier("integration.use-in-oracle")
                        Text("Selected text becomes context for your Oracle calls. Original exports stay on this iPhone.").font(.system(size: 12)).lineSpacing(4).foregroundStyle(.secondary)
                        if connection.limited { Text("Some text remains in your saved export for a later import pass.").font(.system(size: 12)).foregroundStyle(.secondary) }
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("Imported context").font(JournalStyle.heading(27)).tracking(-0.5)
                            Spacer()
                            NavigationLink { IntegrationItemsView(provider: provider, records: records) } label: { Image(systemName: "ellipsis").font(.system(size: 24)).frame(width: 44, height: 44) }.accessibilityIdentifier("integration.items.more")
                        }
                        ForEach(records.prefix(3)) { record in IntegrationItemLink(record: record) }
                    }.accessibilityElement(children: .contain).accessibilityIdentifier("integration.items")
                    Button("Remove \(connection.demo ? "demo" : "imported data")") { removal = true }.font(.system(size: 13)).foregroundStyle(.secondary).buttonStyle(.plain).disabled(busy).accessibilityIdentifier("integration.remove")
                }
            }.padding(24).padding(.bottom, 28)
        }.background(JournalStyle.background).scrollIndicators(.hidden)
            .navigationTitle("").navigationBarTitleDisplayMode(.inline)
            .task(id: ownerID + (connection?.version ?? "")) {
                let owner = ownerID; records = []
                let loaded = await store.integrations.items(provider: provider, ownerID: owner)
                if !Task.isCancelled && ownerID == owner { records = loaded }
            }
            .fileImporter(isPresented: $picker, allowedContentTypes: [.data, .folder], allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls): let owner = ownerID; perform { try await store.integrations.importFiles(urls, provider: provider, ownerID: owner) }
                case .failure(let failure): error = failure.localizedDescription
                }
            }
            .sheet(isPresented: $nativePicker) {
                NativeIntegrationPicker(provider: provider, access: access) { selected in
                    let owner = ownerID
                    perform {
                        let values = try await access.items(provider, selected: selected)
                        try await store.integrations.importItems(values, provider: provider, ownerID: owner)
                    }
                }.journalSheet()
            }
            .confirmationDialog("Remove \(provider.name) data from this iPhone?", isPresented: $removal, titleVisibility: .visible) {
                Button("Remove", role: .destructive) {
                    do { try store.integrations.remove(provider, ownerID: ownerID); records = [] } catch { self.error = error.localizedDescription }
                }
            }
            .accessibilityIdentifier("integration.detail.\(provider.id)")
    }
    private func perform(_ work: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }; busy = true; error = nil
        Task { defer { busy = false }; do { try await work() } catch { self.error = error.localizedDescription } }
    }
}

private struct NativeIntegrationPicker: View {
    let provider: IntegrationProvider
    let access: NativeIntegrationAccess
    var onImport: (Set<String>) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<String> = []
    var body: some View {
        NavigationStack {
            List {
                ForEach(access.calendars, id: \.calendarIdentifier) { calendar in
                    Button { if !selected.insert(calendar.calendarIdentifier).inserted { selected.remove(calendar.calendarIdentifier) } } label: {
                        HStack {
                            Circle().fill(Color(cgColor: calendar.cgColor)).frame(width: 10, height: 10)
                            VStack(alignment: .leading, spacing: 4) { Text(calendar.title); Text(calendar.source.title).font(.caption).foregroundStyle(.secondary) }
                            Spacer()
                            Image(systemName: selected.contains(calendar.calendarIdentifier) ? "checkmark.circle.fill" : "circle").foregroundStyle(DiscoveryStyle.forest)
                        }
                    }.buttonStyle(.plain)
                }
            }.navigationTitle(provider == .reminders ? "Your lists" : "Your calendars").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Import") { onImport(selected); dismiss() }.disabled(selected.isEmpty) }
                }
        }
    }
}

private struct IntegrationItemsView: View {
    let provider: IntegrationProvider
    let records: [IntegrationItem]
    @State private var search = ""
    var body: some View {
        ScrollView { LazyVStack(spacing: 12) {
            ForEach(records.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) || $0.text.localizedCaseInsensitiveContains(search) }) { IntegrationItemLink(record: $0) }
        }.padding(22) }.background(JournalStyle.background).navigationTitle(provider.name).navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, prompt: "Search imported context")
    }
}
private struct IntegrationItemLink: View {
    let record: IntegrationItem
    var body: some View {
        NavigationLink {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text(record.title).font(JournalStyle.heading(32)).tracking(-0.7)
                    Text(record.source).font(.system(size: 12)).foregroundStyle(.secondary)
                    Text(record.text).font(.system(size: 16)).lineSpacing(6).textSelection(.enabled)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(24)
            }.background(JournalStyle.background).navigationBarTitleDisplayMode(.inline).accessibilityIdentifier("integration.item.full")
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack { Text(record.title).font(.system(size: 15, weight: .medium)).lineLimit(2); Spacer(minLength: 5); Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(.secondary) }
                Text(record.text).font(.system(size: 13)).lineSpacing(3).foregroundStyle(.secondary).lineLimit(2)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(17).background(JournalStyle.surface.opacity(0.5), in: RoundedRectangle(cornerRadius: 19))
        }.buttonStyle(.plain).accessibilityIdentifier("integration.item.\(record.id)")
    }
}

struct IntegrationLogo: View {
    let provider: IntegrationProvider
    var size: CGFloat = 40
    private var color: Color {
        switch provider {
        case .claude: Color(red: 0.76, green: 0.39, blue: 0.27)
        case .instagram: Color(red: 0.75, green: 0.19, blue: 0.47)
        case .metaAI, .gemini, .facebook, .googleDocs, .googleCalendar, .outlookCalendar, .linkedIn: .blue
        case .obsidian: .purple
        case .evernote: .green
        case .appleNotes: Color(red: 0.77, green: 0.57, blue: 0.07)
        case .todoist: .red
        default: DiscoveryStyle.forest
        }
    }
    var body: some View {
        Group {
            if let asset = provider.asset { Image(asset).resizable().scaledToFit().padding(size * 0.22) }
            else if provider == .linkedIn { Text("in").font(.system(size: size * 0.49, weight: .bold)) }
            else { Image(systemName: provider.symbol).font(.system(size: size * 0.46, weight: .medium)) }
        }.foregroundStyle(color).frame(width: size, height: size).background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: size * 0.29))
            .accessibilityHidden(true)
    }
}
