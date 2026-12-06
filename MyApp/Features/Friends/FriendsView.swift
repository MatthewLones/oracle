import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

// Drag hit testing needs current rectangles, but measuring a lazy section must
// not invalidate that same section's layout while it enters/leaves the viewport.
private final class TribeSectionFrames {
    var values: [String: CGRect] = [:]
}

struct FriendsView: View {
    var showsHeading = true
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showingCode = false
    @State private var editingCircleID: String?
    @State private var circleName = ""
    @State private var editingName = false
    @State private var deletingCircle: FriendCircle?
    @State private var targetedCircleID: String?
    @State private var moveFeedback = 0
    @State private var activeMemberID: String?
    @State private var activeSourceCircleID: String?
    @State private var dragLocation: CGPoint?
    @State private var sectionFrames = TribeSectionFrames()
    private var circles: FriendCircles { store.tribes }

    var body: some View {
        GeometryReader { viewport in
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    if showsHeading {
                        PageHeading("Tribes") {
                            CircleIconButton(symbol: "qrcode", label: "Your QR code") { showingCode = true }
                        }
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 36) {
                            NavigationLink { BookLibraryView() } label: {
                                Label("Your library", systemImage: "books.vertical").font(JournalStyle.heading(24))
                            }.buttonStyle(.plain).accessibilityIdentifier("books.open")
                            ForEach(circles.circles) { circle in section(circle) }
                            footer
                            if let error = circles.persistenceError { Text(error).font(.footnote).foregroundStyle(.red) }
                        }.padding(.horizontal, 22).padding(.top, 18).padding(.bottom, 36)
                            .background(TribeDragAutoScroller(location: dragLocation))
                    }.scrollIndicators(.hidden).accessibilityIdentifier("friends.circles")
                }
                if let memberID = activeMemberID, let dragLocation {
                    avatar(memberID, size: 92)
                        .clipShape(Circle()).overlay(Circle().stroke(.white.opacity(0.85), lineWidth: 3))
                        .shadow(color: .black.opacity(0.22), radius: 14, y: 8)
                        .position(x: dragLocation.x - viewport.frame(in: .global).minX,
                                  y: dragLocation.y - viewport.frame(in: .global).minY - 14)
                        .allowsHitTesting(false).accessibilityHidden(true).zIndex(10)
                }
            }
        }.frame(maxWidth: .infinity)
            .onAppear { circles.reconcile(friendIDs: store.friends.map(\.id)) }
            .onChange(of: store.state.seed.friendIDs) { _, _ in circles.reconcile(friendIDs: store.friends.map(\.id)) }
            .onDisappear { finishDrag(commit: false) }
            .sheet(isPresented: $showingCode) { QRCodeSheet(person: store.me).journalSheet() }
            .alert(editingCircleID == nil ? "New tribe" : "Rename tribe", isPresented: $editingName) {
                TextField("Tribe name", text: $circleName).accessibilityIdentifier("friends.circle.name")
                Button("Cancel", role: .cancel) { editingCircleID = nil }
                if let editingCircleID {
                    Button("Save") { _ = circles.rename(editingCircleID, to: circleName) }.disabled(cleanName.isEmpty)
                } else {
                    Button("Create group") { _ = circles.create(name: circleName, kind: .group) }.disabled(cleanName.isEmpty)
                    Button("Create main level") { _ = circles.create(name: circleName, kind: .main) }.disabled(cleanName.isEmpty)
                }
            } message: {
                if editingCircleID == nil { Text("Groups are independent. Main levels form your closeness hierarchy.") }
            }
            .confirmationDialog("Remove empty tribe?", isPresented: Binding(get: { deletingCircle != nil }, set: { if !$0 { deletingCircle = nil } }), titleVisibility: .visible) {
                if let deletingCircle {
                    Button("Remove \(deletingCircle.name)", role: .destructive) { _ = circles.deleteIfEmpty(deletingCircle.id); self.deletingCircle = nil }
                }
                Button("Cancel", role: .cancel) { deletingCircle = nil }
            } message: {
                Text(deletingCircle?.kind == .main ? "This removes an empty closeness level. Existing posts keep their original audience. You can create a new level later." : "Only this empty tribe will be removed.")
            }
            .sensoryFeedback(.selection, trigger: moveFeedback) { _, _ in store.state.hapticsEnabled }
    }

    private var cleanName: String { circleName.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var footer: some View {
        VStack(spacing: 14) {
            Button {
                editingCircleID = nil; circleName = ""; editingName = true
            } label: {
                Label("New tribe", systemImage: "plus.circle.fill").font(.system(size: 17, weight: .semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 18)
                    .background(JournalStyle.field, in: RoundedRectangle(cornerRadius: 20))
            }.buttonStyle(.plain).accessibilityIdentifier("friends.circle.add")
        }
    }

    private func section(_ circle: FriendCircle) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(circle.name).font(JournalStyle.heading(28)).tracking(-0.6)
                        .lineLimit(2).accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: 0)
                Menu {
                    Button("Rename", systemImage: "pencil") { editingCircleID = circle.id; circleName = circle.name; editingName = true }
                    Button("Move up", systemImage: "arrow.up") { _ = circles.reorder(circle.id, by: -1) }
                    Button("Move down", systemImage: "arrow.down") { _ = circles.reorder(circle.id, by: 1) }
                    if circle.memberIDs.isEmpty { Button("Delete empty tribe", systemImage: "trash", role: .destructive) { deletingCircle = circle } }
                } label: { Image(systemName: "ellipsis").font(.system(size: 20)).frame(width: 38, height: 44) }
                    .accessibilityLabel("Options for \(circle.name)").accessibilityIdentifier("friends.circle.options.\(circle.id)")
            }.buttonStyle(.plain)
            let members = circle.memberIDs.filter { store.state.seed.friendIDs.contains($0) || FriendCircles.sampleSeed($0) != nil }
            if members.isEmpty {
                RoundedRectangle(cornerRadius: 20).stroke(JournalStyle.line, lineWidth: 1)
                    .frame(height: 100).accessibilityLabel("Empty tribe, \(circle.name)")
            } else {
                memberGrid(members, circleID: circle.id)
            }
        }.padding(.vertical, 8)
            .background {
                RoundedRectangle(cornerRadius: 22).fill(JournalStyle.field.opacity(targetedCircleID == circle.id ? 0.9 : 0))
                    .overlay(RoundedRectangle(cornerRadius: 22).stroke(.primary.opacity(targetedCircleID == circle.id ? 0.12 : 0), lineWidth: 1))
                    .padding(-10)
            }.contentShape(Rectangle())
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                sectionFrames.values[circle.id] = $0
                if let dragLocation { updateTarget(at: dragLocation) }
            }
            .onDisappear { sectionFrames.values.removeValue(forKey: circle.id) }
            .animation(reduceMotion ? nil : .spring(duration: 0.24), value: targetedCircleID)
    }

    private func memberGrid(_ members: [String], circleID: String) -> some View {
        // Stable rows keep a held portrait mounted during edge scrolling and
        // avoid nested lazy layout estimates when a new tribe is inserted.
        VStack(spacing: 26) {
            ForEach(Array(stride(from: 0, to: members.count, by: 3)), id: \.self) { start in
                HStack(alignment: .top, spacing: 22) {
                    ForEach(0..<3, id: \.self) { column in
                        if start + column < members.count {
                            tile(members[start + column], circleID: circleID).frame(maxWidth: .infinity)
                        } else {
                            Color.clear.frame(maxWidth: .infinity).frame(height: 1)
                        }
                    }
                }
            }
        }
    }

    private func tile(_ memberID: String, circleID: String) -> some View {
        NavigationLink {
            if let seed = FriendCircles.sampleSeed(memberID) { SampleFriendProfile(seed: seed) }
            else { PersonDetailView(personID: memberID) }
        } label: {
            VStack(spacing: 9) {
                avatar(memberID, size: 78)
                    .opacity(activeMemberID == memberID && activeSourceCircleID == circleID ? 0.22 : 1)
                    .scaleEffect(activeMemberID != nil && targetedCircleID == circleID && activeMemberID != memberID ? 0.94 : 1)
                    .contentShape(Circle())
                    .gesture(liftGesture(memberID, circleID: circleID))
                Text(memberName(memberID)).font(.system(size: 13, weight: .medium))
                    .lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity)
                    .contentShape(Rectangle()).contextMenu { moveMenu(memberID: memberID, circleID: circleID) }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel(memberName(memberID)).accessibilityHint("View profile. Hold portrait to move between tribes.")
            .accessibilityIdentifier("friends.member.\(memberID)")
            .accessibilityActions {
                ForEach(circles.circles.filter { $0.id != circleID }) { destination in
                    Button("\(destination.kind == .main ? "Move to" : "Add to") \(destination.name)") {
                        if circles.move(memberID, to: destination.id) { moveFeedback += 1 }
                    }
                }
            }
    }

    private func liftGesture(_ memberID: String, circleID: String) -> TribePortraitDragGesture {
        TribePortraitDragGesture(began: { point in
            activeMemberID = memberID; activeSourceCircleID = circleID
            dragLocation = point; moveFeedback += 1
            updateTarget(at: point)
        }, moved: { point in
            dragLocation = point; updateTarget(at: point)
        }, ended: { commit in finishDrag(commit: commit) })
    }

    private func updateTarget(at point: CGPoint) {
        let target = sectionFrames.values.first { $0.value.insetBy(dx: -12, dy: -8).contains(point) }?.key
        if target != targetedCircleID { targetedCircleID = target; if target != nil { moveFeedback += 1 } }
    }

    private func finishDrag(commit: Bool) {
        if commit, let memberID = activeMemberID, let target = targetedCircleID, circles.move(memberID, to: target) { moveFeedback += 1 }
        activeMemberID = nil; activeSourceCircleID = nil; dragLocation = nil; targetedCircleID = nil
    }

    @ViewBuilder private func avatar(_ memberID: String, size: CGFloat) -> some View {
        if let seed = FriendCircles.sampleSeed(memberID) {
            DiscoveryAnonymousAvatar(seed: seed).frame(width: size, height: size).clipShape(Circle())
        } else if let person = store.person(memberID) { AvatarView(person: person, size: size) }
        else { Circle().fill(JournalStyle.field).frame(width: size, height: size).overlay(Image(systemName: "person.fill")) }
    }

    private func moveMenu(memberID: String, circleID: String) -> some View {
        Group {
            Menu("Move to main level", systemImage: "person.2.crop.square.stack") {
                ForEach(circles.mainTribes.filter { $0.id != circleID }) { destination in
                    Button(destination.name) { if circles.move(memberID, to: destination.id) { moveFeedback += 1 } }
                }
            }
            ForEach(circles.groups) { group in
                let included = group.memberIDs.contains(memberID)
                Button("\(included ? "Remove from" : "Add to") \(group.name)", systemImage: included ? "minus.circle" : "plus.circle") {
                    if circles.setGroupMembership(memberID, groupID: group.id, included: !included) { moveFeedback += 1 }
                }
            }
        }
    }

    private func memberName(_ memberID: String) -> String {
        if let seed = FriendCircles.sampleSeed(memberID) { return sampleFriendName(seed) }
        return store.person(memberID)?.name.components(separatedBy: " ").first ?? "Friend"
    }
}

private func sampleFriendName(_ seed: Int) -> String {
    let filename = DiscoveryAvatarCatalog.filenames.indices.contains(seed) ? DiscoveryAvatarCatalog.filenames[seed] : "Friend"
    return filename.replacingOccurrences(of: ".png", with: "").replacingOccurrences(of: "-", with: " ").capitalized
}

private struct SampleFriendProfile: View {
    let seed: Int
    private var person: Person {
        Person(id: "sample-animal-\(seed)", name: sampleFriendName(seed),
               username: sampleFriendName(seed).replacingOccurrences(of: " ", with: "").lowercased(),
               avatar: DiscoveryAvatarCatalog.filename(seed: seed), homebase: "")
    }
    var body: some View {
        ProfileView(personID: person.id, suppliedPerson: person)
            .navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
            .accessibilityIdentifier("friends.sample.profile")
    }
}

struct QRCodeSheet: View {
    let person: Person
    var body: some View {
        VStack(spacing: 24) {
            SheetHeader(title: "Your profile code")
            Spacer()
            AvatarView(person: person, size: 80)
            Text("@\(person.username)").font(JournalStyle.heading(30))
            if let image = codeImage {
                Image(uiImage: image).interpolation(.none).resizable().scaledToFit()
                    .frame(width: 220, height: 220).padding(20).background(.white, in: RoundedRectangle(cornerRadius: 24))
                    .accessibilityLabel("QR code for \(person.name)'s profile")
            }
            ShareLink(item: profileURL(for: person)) {
                Label("Share Profile", systemImage: "square.and.arrow.up")
            }.buttonStyle(OutlineButtonStyle()).padding(.horizontal, 40)
            Spacer()
        }
    }
    private var codeImage: UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(profileURL(for: person).absoluteString.utf8)
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

func profileURL(for person: Person) -> URL {
    var components = URLComponents()
    components.scheme = "journal"
    components.host = "profile"
    components.path = "/\(person.id)"
    return components.url ?? URL(string: "journal://profile")!
}

