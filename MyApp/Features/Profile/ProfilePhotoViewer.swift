import SwiftUI

/// Use only where an avatar itself should open a photo; wrapping every shared
/// AvatarView would steal existing feed/profile navigation buttons.
struct ProfilePhotoAvatar: View {
    let person: Person
    var size: CGFloat = 90
    var canEdit = false
    var identifier: String? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var transition
    @State private var showing = false
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Button { showing = true } label: { AvatarView(person: person, size: size) }
                .buttonStyle(.plain).accessibilityLabel("View profile photo of \(person.name)")
                .accessibilityIdentifier(identifier ?? "profile.avatar.\(person.id)")
                .accessibilityValue(person.avatar.hasPrefix("ProfileAvatars/") ? "Custom photo" : "Profile photo")
                .matchedTransitionSource(id: person.id, in: transition)
            if canEdit {
                ProfilePhotoEditButton(identifier: identifier.map { $0 + ".edit" } ?? "profile.photo.edit")
                    .offset(x: 9, y: 9)
            }
        }
        .fullScreenCover(isPresented: $showing) {
            if reduceMotion { ProfilePhotoViewer(person: person, allowsEditing: canEdit).presentationBackground(.ultraThinMaterial) }
            else {
                ProfilePhotoViewer(person: person, allowsEditing: canEdit)
                    .navigationTransition(.zoom(sourceID: person.id, in: transition))
                    .presentationBackground(.ultraThinMaterial)
            }
        }
    }
}

struct ProfilePhotoViewer: View {
    let person: Person
    var allowsEditing = false
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drag = CGSize.zero
    private var current: Person { store.person(person.id) ?? person }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if let image = MediaLibrary.shared.image(for: current.avatar) {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height).clipped()
                        .blur(radius: 55).opacity(0.24).ignoresSafeArea().accessibilityHidden(true)
                }
                Button { dismiss() } label: {
                    Color.black.opacity(max(0.12, 0.30 - Double(abs(drag.height) / max(1, geometry.size.height)) * 0.2))
                        .ignoresSafeArea()
                }.buttonStyle(.plain).accessibilityLabel("Close profile photo")
                    .accessibilityIdentifier("profile.photo.background")
                Group {
                    if let image = MediaLibrary.shared.image(for: current.avatar) {
                        Image(uiImage: image).resizable().scaledToFit()
                    } else { AvatarView(person: current, size: min(geometry.size.width - 40, 340)) }
                }
                .frame(maxWidth: geometry.size.width, maxHeight: geometry.size.height * 0.8)
                .contentShape(Rectangle()).offset(drag)
                .scaleEffect(reduceMotion ? 1 : max(0.8, 1 - abs(drag.height) / max(1, geometry.size.height)))
                .onTapGesture { dismiss() }
                .gesture(DragGesture(minimumDistance: 12)
                    .onChanged { drag = $0.translation }
                    .onEnded { value in
                        if hypot(value.translation.width, value.translation.height) > 85
                            || hypot(value.predictedEndTranslation.width, value.predictedEndTranslation.height) > 180 { dismiss() }
                        else { withAnimation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.08)) { drag = .zero } }
                    })
                .accessibilityLabel("Profile photo of \(current.name)")
                .accessibilityIdentifier("profile.photo.image")
                VStack {
                    HStack {
                        Button { dismiss() } label: {
                            Image(systemName: "xmark").font(.system(size: 18, weight: .semibold))
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("Close photo").accessibilityIdentifier("profile.photo.close")
                        Spacer()
                        if allowsEditing && person.id == store.me.id {
                            ProfilePhotoEditButton(viewerStyle: true, identifier: "profile.photo.viewer.edit")
                        }
                    }.padding(.horizontal, 16).padding(.top, 8)
                    Spacer()
                }.foregroundStyle(.white)
            }
        }.background(.ultraThinMaterial).statusBarHidden()
    }
}
