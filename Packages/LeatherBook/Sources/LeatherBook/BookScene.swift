import Foundation
import RealityKit
import SwiftUI
import ImageIO
import simd
#if canImport(UIKit)
import UIKit
#endif

/// Owns the RealityKit scene: the rigged book, its engraved leather material, lighting,
/// the camera, and one `progress` value (0 = closed, 1 = camera square on the title page)
/// that drives the opening animation and the camera together.
@MainActor
@Observable
public final class BookScene {
    // MARK: public state
    public private(set) var variant: BookVariant
    public var name: String { didSet { if name != oldValue { engravedName = nil; scheduleEngrave() } } }
    public var style: EngravingStyle { didSet { if style != oldValue { scheduleEngrave() } } }
    public var ornament: Bool = true { didSet { if ornament != oldValue { scheduleEngrave() } } }
    public private(set) var isLoaded = false
    /// Per-frame value; not observed (would re-render SwiftUI every frame). Use `isClosed` in views.
    @ObservationIgnored public private(set) var progress: Float = 0
    /// True while the book is resting closed. Observed, changes rarely.
    public private(set) var isClosed = true
    /// Set to 0 or 1 to animate; the zoom gesture writes values in between.
    public var target: Float = 0 { didSet { if target < 0.99 { didFireOpen = false }; if target > 0 { isClosed = false } } }
    public var hapticsEnabled = true
    public var showsDesk = true { didSet { desk?.isEnabled = showsDesk } }
    public private(set) var loadError: String?
    /// Set only after the generated maps are assigned to the imported Leather slot.
    public private(set) var engravedName: String?
    public private(set) var engravingError: String?
    @ObservationIgnored private var loadingTask: Task<Void, Error>?
    public var onFullyOpen: (() -> Void)?

    /// Tweak if the environment lighting reads too bright or dark on device.
    public var environmentIntensityExponent: Float = 0.0 { didSet { applyIBLIntensity() } }

    // MARK: scene graph
    public let root = Entity()
    let camera = PerspectiveCamera()
    private var bookEntity: Entity?
    private var leather: Entity?
    private var leatherMaterialIndices: [Int] = []
    private var openController: AnimationPlaybackController?
    private var iblEntity: Entity?
    private var desk: ModelEntity?

    // MARK: engraving
    private var spec: BookSpec?
    private var engraver: NameEngraver?
    private var textures: (albedo: TextureResource, normal: TextureResource, rough: TextureResource, metal: TextureResource)?
    @ObservationIgnored private var engraveTask: Task<Void, Never>?
    @ObservationIgnored private var engraverLoadTask: Task<Void, Never>?
    @ObservationIgnored private var environmentTask: Task<Void, Never>?
    @ObservationIgnored private var variantRevision = 0
    @ObservationIgnored private var stageReady = false

    // MARK: motion
    @ObservationIgnored private var velocity: Float = 0
    @ObservationIgnored private var didFireOpen = false
    @ObservationIgnored private var lastProgress: Float = 0
    var viewportAspect: Float = 9.0 / 19.5 { didSet { computePoses() } }
    private var closedPose = Transform()
    private var pagePose = Transform()
    var updateSubscription: EventSubscription?

    public init(variant: BookVariant = .oxbloodPebbled, name: String = "Matthew Lones", style: EngravingStyle? = nil) {
        self.variant = variant
        self.name = name
        self.style = style ?? variant.defaultStyle
        camera.camera.fieldOfViewInDegrees = 35
        root.addChild(camera)
    }

    deinit {
        loadingTask?.cancel()
        engraverLoadTask?.cancel()
        engraveTask?.cancel()
        environmentTask?.cancel()
    }

    // MARK: - Loading

    public func load() async throws {
        if isLoaded { return }
        if let loadingTask { return try await loadingTask.value }
        let task = Task { @MainActor in try await self.loadContents() }
        loadingTask = task
        do { try await task.value; loadingTask = nil; loadError = nil }
        catch {
            loadingTask = nil
            if isLoaded { loadError = nil }
            else if !(error is CancellationError) { loadError = error.localizedDescription }
            throw error
        }
    }

    private func loadContents() async throws {
        let spec = try BookSpec.load()
        self.spec = spec
        computePoses()
        camera.transform = closedPose
        setUpStage()
        try await loadVariant(variant)
        // Studio lighting is an enhancement, never a dependency of the rig.
        // Start it only after the real model can already be drawn and opened.
        startEnvironmentLighting()
    }

    /// Swap to another leather. Keeps name, style and progress.
    public func setVariant(_ v: BookVariant) async throws {
        guard v != variant || bookEntity == nil else { return }
        variant = v
        try await loadVariant(v)
    }

    private func loadVariant(_ v: BookVariant) async throws {
        guard let spec, let url = v.url("Book_\(v.rawValue)", "usdz") else { throw CocoaError(.fileNoSuchFile) }
        variantRevision += 1
        let revision = variantRevision
        engraverLoadTask?.cancel()
        engraveTask?.cancel()
        let preparation = Task.detached(priority: .utility) {
            try Task.checkCancellation()
            let engraver = try NameEngraver(variant: v, spec: spec)
            try Task.checkCancellation()
            return engraver
        }
        let book: Entity
        do { book = try await Entity(contentsOf: url) }
        catch { preparation.cancel(); throw error }
        guard !Task.isCancelled, revision == variantRevision, variant == v else {
            preparation.cancel()
            throw CancellationError()
        }
        // A model is ready only when its supplied opening clip is present.
        guard let holder = book.firstDescendant(includingSelf: true, where: { !$0.availableAnimations.isEmpty }),
              let animation = holder.availableAnimations.first else {
            preparation.cancel()
            throw CocoaError(.fileReadCorruptFile)
        }

        // RealityKit folds this skinned USDZ's child meshes into BookRig's
        // ModelComponent. The CoverLeather child remains a transform only.
        // Resolve the actual imported material binding, preserving all paper,
        // page-edge, headband and pastedown slots on the combined model.
        guard let cover = book.firstDescendant(includingSelf: true, where: { entity in
            entity.components[ModelComponent.self]?.materials.contains(where: { $0.name == "Leather" }) == true
        }), let coverModel = cover.components[ModelComponent.self] else {
            preparation.cancel()
            throw CocoaError(.fileReadCorruptFile)
        }
        bookEntity?.removeFromParent()
        bookEntity = book
        engraver = nil
        textures = nil
        engravedName = nil
        engravingError = nil
        leather = cover
        leatherMaterialIndices = coverModel.materials.indices.filter { coverModel.materials[$0].name == "Leather" }
        applyLighting(to: book)
        root.addChild(book)
        openController = holder.playAnimation(animation, transitionDuration: 0, startsPaused: true)
        applyProgress()
        isLoaded = true

        // The USDZ's native materials display immediately. Personalised maps
        // arrive later without blocking the cover or its opening animation.
        engraverLoadTask = Task { [weak self] in
            do {
                let prepared = try await withTaskCancellationHandler {
                    try await preparation.value
                } onCancel: { preparation.cancel() }
                try Task.checkCancellation()
                guard let self, self.variantRevision == revision, self.variant == v else { return }
                self.engraver = prepared
                self.scheduleEngrave()
            } catch {
                guard !Task.isCancelled, let self, self.variantRevision == revision else { return }
                self.engravingError = error.localizedDescription
            }
        }
    }

    private func setUpStage() {
        guard !stageReady else { return }
        stageReady = true
        // warm key light from upper left, casting soft shadows across the grain
        let key = DirectionalLight()
        key.light.color = .init(red: 1.0, green: 0.94, blue: 0.86, alpha: 1)
        key.light.intensity = 1800
        key.shadow = DirectionalLightComponent.Shadow(maximumDistance: 1.0, depthBias: 1.0)
        key.look(at: [0.075, 0, -0.11], from: [-0.45, 0.75, 0.35], relativeTo: nil)
        root.addChild(key)

        // dark walnut-ish desk so the book has something to sit on
        var deskMat = PhysicallyBasedMaterial()
        deskMat.baseColor = .init(tint: .init(red: 0.09, green: 0.055, blue: 0.035, alpha: 1))
        deskMat.roughness = 0.45
        let desk = ModelEntity(mesh: .generatePlane(width: 2.5, depth: 2.5), materials: [deskMat])
        desk.position = [0.075, -0.0002, -0.11]
        if let ibl = iblEntity { desk.components.set(ImageBasedLightReceiverComponent(imageBasedLight: ibl)) }
        root.addChild(desk)
        self.desk = desk
        desk.isEnabled = showsDesk
    }

    private func startEnvironmentLighting() {
        guard iblEntity == nil, environmentTask == nil,
              let url = Bundle.module.url(forResource: "StudyEnvironment", withExtension: "exr", subdirectory: "Shared") else { return }
        environmentTask = Task(priority: .utility) { [weak self] in
            let image = await Task.detached(priority: .utility) { () -> CGImage? in
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
                return CGImageSourceCreateImageAtIndex(source, 0, nil)
            }.value
            guard !Task.isCancelled, let image else { return }
            do {
                let environment = try await EnvironmentResource(equirectangular: image)
                try Task.checkCancellation()
                guard let self else { return }
                let ibl = Entity()
                ibl.components.set(ImageBasedLightComponent(source: .single(environment), intensityExponent: self.environmentIntensityExponent))
                ibl.orientation = simd_quatf(angle: .pi, axis: [0, 1, 0])
                self.root.addChild(ibl)
                self.iblEntity = ibl
                if let book = self.bookEntity { self.applyLighting(to: book) }
                if let desk = self.desk { desk.components.set(ImageBasedLightReceiverComponent(imageBasedLight: ibl)) }
            } catch { /* Keep the native key lighting if optional IBL is unavailable. */ }
        }
    }

    private func applyLighting(to book: Entity) {
        book.visit { entity in
            guard entity.components.has(ModelComponent.self) else { return }
            if let ibl = self.iblEntity { entity.components.set(ImageBasedLightReceiverComponent(imageBasedLight: ibl)) }
            entity.components.set(GroundingShadowComponent(castsShadow: true))
        }
    }

    private func applyIBLIntensity() {
        guard let ibl = iblEntity, var c = ibl.components[ImageBasedLightComponent.self] else { return }
        c.intensityExponent = environmentIntensityExponent
        ibl.components.set(c)
    }

    // MARK: - Engraving

    private func scheduleEngrave() {
        engraveTask?.cancel()
        engravingError = nil
        engraveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(90))   // debounce typing
            guard !Task.isCancelled else { return }
            await self?.engraveNow()
        }
    }

    private func engraveNow() async {
        guard let engraver, let leather else { return }
        let revision = variantRevision
        let text = name, finish = style, rules = ornament
        let maps = await Task.detached(priority: .userInitiated) {
            engraver.engrave(text: text, style: finish, ornament: rules)
        }.value
        func stillCurrent() -> Bool {
            !Task.isCancelled && revision == variantRevision && self.leather === leather
                && text == name && finish == style && rules == ornament
        }
        guard stillCurrent() else { return }
        do {
            // Build a new set and attach it atomically. An older cancelled GPU
            // upload must never overwrite textures belonging to a newer name.
            let a = try await TextureResource(image: maps.albedo, options: .init(semantic: .color))
            guard stillCurrent() else { return }
            let n = try await TextureResource(image: maps.normal, options: .init(semantic: .normal))
            guard stillCurrent() else { return }
            let r = try await TextureResource(image: maps.roughness, options: .init(semantic: .scalar))
            guard stillCurrent() else { return }
            let m = try await TextureResource(image: maps.metallic, options: .init(semantic: .scalar))
            guard stillCurrent() else { return }
            var material = PhysicallyBasedMaterial()
            material.baseColor = .init(texture: .init(a))
            material.normal = .init(texture: .init(n))
            material.roughness = .init(scale: 1, texture: .init(r))
            material.metallic = .init(scale: 1, texture: .init(m))
            if var model = leather.components[ModelComponent.self] {
                textures = (a, n, r, m)
                for index in leatherMaterialIndices where model.materials.indices.contains(index) {
                    model.materials[index] = material
                }
                leather.components.set(model)
                engravedName = text
                engravingError = nil
            } else {
                engravingError = "The book's leather material is unavailable."
            }
        } catch {
            if stillCurrent() { engravingError = error.localizedDescription }
        }
    }

    // MARK: - Opening / camera

    public func open() {
        target = 1
        if progress > 0.995, abs(velocity) < 0.03 { onFullyOpen?() }
    }
    public func close() { target = 0 }

    /// Called every frame from the RealityView update subscription.
    func tick(_ dt: Float) {
        guard isLoaded, abs(target - progress) > 0.0001 || abs(velocity) > 0.0001 else { return }
        let dt = min(dt, 1.0 / 30)
        let w: Float = 9                                     // spring stiffness (critically damped)
        velocity += (w * w * (target - progress) - 2 * w * velocity) * dt
        progress += velocity * dt
        applyProgress()
        hapticsIfNeeded()
        let closed = progress < 0.02 && target == 0
        if closed != isClosed { isClosed = closed }
        if target >= 0.99, !didFireOpen, progress > 0.995, abs(velocity) < 0.03 {
            didFireOpen = true
            onFullyOpen?()
        }
    }

    private func applyProgress() {
        let p = min(max(progress, 0), 1)
        if let c = openController {
            c.time = c.duration * Double(min(p / 0.65, 1))     // cover is open by 65%
        }
        let t = smootherstep(min(max((p - 0.08) / 0.92, 0), 1))   // camera
        camera.transform = Transform(
            scale: .one,
            rotation: simd_slerp(closedPose.rotation, pagePose.rotation, t),
            translation: mix(closedPose.translation, pagePose.translation, t: t))
    }

    private func computePoses() {
        guard let spec else { return }
        let bc = SIMD3<Float>(spec.bookCenter[0], spec.bookCenter[1], spec.bookCenter[2])
        let helper = Entity()
        let dir = simd_normalize(SIMD3<Float>(0.12, 1.0, 0.85))
        helper.look(at: bc, from: bc + dir * max(0.40, 0.32 / max(viewportAspect, 0.5)), upVector: [0, 1, 0], relativeTo: nil)
        closedPose = helper.transform

        // square above the title page; the page exactly covers the screen at progress 1
        let pc = SIMD3<Float>(spec.pageCenter[0], spec.pageCenter[1], spec.pageCenter[2])
        let halfFov = camera.camera.fieldOfViewInDegrees * .pi / 360
        let dH = spec.pageHeight / (2 * tan(halfFov))
        let dW = spec.pageWidth / (2 * tan(halfFov) * viewportAspect)
        let d = min(dH, dW) * 0.985
        helper.look(at: pc, from: pc + [0, d, 0], upVector: [0, 0, -1], relativeTo: nil)
        pagePose = helper.transform
        if isLoaded { applyProgress() }
    }

    private func hapticsIfNeeded() {
        #if os(iOS)
        let p = progress
        guard hapticsEnabled else { lastProgress = p; return }
        defer { lastProgress = p }
        if lastProgress < 0.33, p >= 0.33 { UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5) }
        if lastProgress < 0.63, p >= 0.63 { UIImpactFeedbackGenerator(style: .medium).impactOccurred(intensity: 0.8) }
        if lastProgress > 0.05, p <= 0.05, target == 0 { UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.6) }
        #endif
    }

    /// Paper texture shared by the 3D title page and the 2D page screen (that is what hides the cut).
    @ObservationIgnored public lazy var paperImage: CGImage? = {
        guard let url = Bundle.module.url(forResource: "paper_albedo", withExtension: "png", subdirectory: "Shared"),
              let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }()
}

// MARK: - small helpers

@inline(__always) func smootherstep(_ t: Float) -> Float { t * t * t * (t * (6 * t - 15) + 10) }
@inline(__always) func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, t: Float) -> SIMD3<Float> { a + (b - a) * t }

extension Entity {
    func visit(_ body: (Entity) -> Void) {
        body(self)
        for c in children { c.visit(body) }
    }

    func firstDescendant(includingSelf: Bool = false, where pred: (Entity) -> Bool) -> Entity? {
        if includingSelf, pred(self) { return self }
        for c in children {
            if pred(c) { return c }
            if let f = c.firstDescendant(where: pred) { return f }
        }
        return nil
    }
}
