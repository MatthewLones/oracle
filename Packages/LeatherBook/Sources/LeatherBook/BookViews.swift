import SwiftUI
import RealityKit

/// The 3D book. Pinch out (or tap) to open: the cover swings open while the camera dives onto the
/// title page, then the view cross-fades to your 2D `page` content on the same paper texture.
/// Pinch in (or call `scene.close()`) on the page to go back.
public struct BookExperienceView<Page: View>: View {
    @Bindable var scene: BookScene
    @State private var reading = false
    @State private var pinchBase: Float?
    private let page: () -> Page
    private let openOnAppear: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(scene: BookScene, openOnAppear: Bool = false, @ViewBuilder page: @escaping () -> Page) {
        self.scene = scene
        self.page = page
        self.openOnAppear = openOnAppear
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack {
                BookSceneSurface(scene: scene)
                .gesture(openPinch)
                .onTapGesture { if !reading { scene.open() } }
                .opacity(reading ? 0 : 1)
                .allowsHitTesting(!reading)

                if reading {
                    PageView(paper: scene.paperImage, content: page)
                        .transition(.opacity)
                        .gesture(MagnifyGesture().onEnded { v in
                            if v.magnification < 0.85 { closeBook() }
                        })
                }
            }
            .onChange(of: scene.target) { _, t in
                if t < 0.5, reading { withAnimation(.easeIn(duration: 0.15)) { reading = false } }
            }
            .onAppear { scene.viewportAspect = Float(geo.size.width / max(geo.size.height, 1)) }
            .onChange(of: geo.size) { _, s in scene.viewportAspect = Float(s.width / max(s.height, 1)) }
        }
        .background(Color.clear)
        .task {
            scene.onFullyOpen = {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { reading = true }
            }
            do { try await scene.load() }
            catch { reading = true }
            if reduceMotion { reading = true }
            else if openOnAppear && scene.isLoaded { scene.open() }
        }
    }

    private var openPinch: some Gesture {
        MagnifyGesture()
            .onChanged { v in
                if pinchBase == nil { pinchBase = scene.target }
                let delta = Float(log2(v.magnification)) * 0.8
                scene.target = min(max((pinchBase ?? 0) + delta, 0), 1)
            }
            .onEnded { v in
                // carry the pinch's momentum a little so a quick flick commits
                let projected = scene.target + Float(v.velocity) * 0.12
                scene.target = projected > 0.45 ? 1 : 0
                pinchBase = nil
            }
    }

    private func closeBook() {
        withAnimation(.easeIn(duration: 0.15)) { reading = false }
        scene.close()
    }
}

/// The 2D page: the same paper texture the 3D title page uses, filling the screen exactly the way the
/// 3D camera framed it, so the hand-off is invisible.
public struct PageView<Content: View>: View {
    let paper: CGImage?
    let content: () -> Content

    public init(paper: CGImage?, @ViewBuilder content: @escaping () -> Content) {
        self.paper = paper
        self.content = content
    }

    public var body: some View {
        GeometryReader { geometry in
            content().frame(width: geometry.size.width, height: geometry.size.height)
        }
        .background {
            Group {
                if let paper {
                    Image(decorative: paper, scale: 1).resizable().scaledToFill()
                } else {
                    Color(red: 0.95, green: 0.92, blue: 0.86)
                }
            }.ignoresSafeArea()
        }
    }
}

/// Customisation UI: leather, name, finish. The book updates live as you type.
public struct BookCustomizerView: View {
    @Bindable var scene: BookScene
    @State private var switching = false

    public init(scene: BookScene) { self.scene = scene }

    public var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                ForEach(BookVariant.allCases) { v in
                    Button {
                        Task {
                            switching = true
                            try? await scene.setVariant(v)
                            scene.style = v.defaultStyle
                            switching = false
                        }
                    } label: {
                        Circle()
                            .fill(v.swatch)
                            .frame(width: 34, height: 34)
                            .overlay(Circle().stroke(.white.opacity(scene.variant == v ? 0.9 : 0.15), lineWidth: 2))
                    }
                    .accessibilityLabel(v.displayName)
                }
            }
            Text(scene.variant.displayName)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.white.opacity(0.75))

            TextField("Name on the cover", text: $scene.name)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.center)
                .autocorrectionDisabled()
                .frame(maxWidth: 320)

            Picker("Finish", selection: $scene.style) {
                ForEach(EngravingStyle.allCases) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 320)

            Toggle("Ornamental rules", isOn: $scene.ornament)
                .frame(maxWidth: 320)
                .foregroundStyle(.white.opacity(0.8))
        }
        .padding()
        .disabled(switching)
    }
}

/// Shared native scene surface for the compact profile cover and full-page opening.
/// One retained BookScene keeps decoded geometry, materials and engraving warm.
public struct BookSceneSurface: View {
    let scene: BookScene
    @State private var updates = BookSurfaceUpdates()
    public init(scene: BookScene) { self.scene = scene }
    public var body: some View {
        GeometryReader { geometry in
            RealityView { content in
                #if os(iOS) || os(macOS)
                content.camera = .virtual
                #endif
                content.add(scene.root)
                let updates = updates
                updates.subscription = content.subscribe(to: SceneEvents.Update.self) { [weak scene, weak updates] event in
                    MainActor.assumeIsolated {
                        if updates?.active == true { scene?.tick(Float(event.deltaTime)) }
                    }
                }
            }
            .onAppear {
                updates.active = true
                scene.viewportAspect = Float(geometry.size.width / max(geometry.size.height, 1))
            }
            .onChange(of: geometry.size) { _, size in
                scene.viewportAspect = Float(size.width / max(size.height, 1))
            }
        }
        .task { if !scene.isLoaded { try? await scene.load() } }
        .onDisappear { updates.active = false }
    }
}

private final class BookSurfaceUpdates {
    var active = true
    var subscription: EventSubscription?
    deinit { subscription?.cancel() }
}
