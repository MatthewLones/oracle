import SwiftUI

struct BookLibraryView: View {
    @Environment(AppStore.self) private var store
    @Namespace private var books
    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 22)], spacing: 26) {
                ForEach(store.friends) { person in
                    NavigationLink {
                        ProfileView(personID: person.id, suppliedPerson: person)
                            .navigationTransition(.zoom(sourceID: person.id, in: books))
                    } label: {
                        BookLibraryCell(person: person)
                            .matchedTransitionSource(id: person.id, in: books)
                    }.buttonStyle(.plain).accessibilityIdentifier("books.person.\(person.id)")
                }
            }.padding(22)
        }.background(JournalStyle.background).navigationTitle("Your library")
            .navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
            .accessibilityIdentifier("books.library")
    }
}

private struct BookLibraryCell: View {
    let person: Person
    @State private var image: UIImage?
    var body: some View {
        VStack(spacing: 10) {
            Group {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                        .rotation3DEffect(.degrees(-12), axis: (x: 0, y: 1, z: 0))
                        .clipShape(RoundedRectangle(cornerRadius: 15))
                        .shadow(color: .black.opacity(0.12), radius: 8, x: 4, y: 6)
                } else { RoundedRectangle(cornerRadius: 15).fill(JournalStyle.surface).overlay(ProgressView()) }
            }.frame(height: 205)
            Text(person.name).font(JournalStyle.heading(22)).lineLimit(1)
        }.task(id: person.avatar) {
            let photo = await PortraitThumbnailCache.shared.image(person.avatar, pixels: 256)
            let index = UserDefaults.standard.integer(forKey: "book.cover.\(person.id)")
            let color = BookCoverPalette.colors[min(BookCoverPalette.colors.count-1, max(0, index))]
            let book = TribeBookPerson(id: person.id, name: person.name, photo: photo, coverColor: color, photoRevision: person.avatar)
            if let still = TribeBookResources.shared.stills.object(forKey: book.cacheKey as NSString) {
                image = still
            } else {
                let cover = TribeCoverTexture.make(book, height: 320)
                TribeBookResources.shared.saveStill(cover, key: book.cacheKey)
                image = cover
            }
        }
    }
}

@MainActor enum BookCoverPalette {
    static let colors: [UIColor] = [
        UIColor(red: 0.79, green: 0.74, blue: 0.67, alpha: 1),
        UIColor(red: 0.52, green: 0.62, blue: 0.55, alpha: 1),
        UIColor(red: 0.30, green: 0.42, blue: 0.55, alpha: 1),
        UIColor(red: 0.61, green: 0.40, blue: 0.31, alpha: 1)]
}
