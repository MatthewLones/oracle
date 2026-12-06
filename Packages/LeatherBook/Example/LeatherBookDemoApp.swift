// Drop this file into a new iOS App target (iOS 18+) that depends on the local LeatherBook package.
// Delete the template's own App/ContentView files first.
import SwiftUI
import LeatherBook

@main
struct LeatherBookDemoApp: App {
    var body: some Scene {
        WindowGroup { DemoRoot() }
    }
}

struct DemoRoot: View {
    @State private var scene = BookScene(variant: .oxbloodPebbled, name: "Matthew Lones")

    var body: some View {
        ZStack(alignment: .bottom) {
            BookExperienceView(scene: scene) {
                // Your 2D page content. It sits on the same paper as the 3D title page.
                VStack(spacing: 18) {
                    Text(scene.name.uppercased())
                        .font(.custom("Georgia", size: 26))
                        .tracking(4)
                    Rectangle().frame(width: 120, height: 1).opacity(0.4)
                    Text("Journal")
                        .font(.custom("Georgia-Italic", size: 18))
                        .opacity(0.7)
                    Spacer().frame(height: 40)
                    Button("Close book") { scene.close() }
                        .font(.footnote)
                }
                .foregroundStyle(Color(red: 0.18, green: 0.13, blue: 0.09))
            }

            if scene.isClosed {
                BookCustomizerView(scene: scene)
                    .background(.ultraThinMaterial.opacity(0.6), in: RoundedRectangle(cornerRadius: 22))
                    .padding()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: scene.isClosed)
        .preferredColorScheme(.dark)
    }
}
